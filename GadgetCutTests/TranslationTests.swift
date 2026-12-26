import XCTest
@testable import GadgetCut

/// Covers the dubbing model: the translated wording replaces the scene text,
/// the original wording stays recoverable, and the voice language follows the
/// translation target.
@MainActor
final class TranslationTests: XCTestCase {
    private func makeModel() -> AppModel {
        AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("GadgetCutTranslate-\(UUID().uuidString)", isDirectory: true))
        )
    }

    private func makeProject() -> Project {
        Project(
            title: "더빙 테스트",
            products: [],
            scenes: [
                Scene(kind: .hook, text: "이거 46달러라고요.", duration: 2.5),
                Scene(kind: .feature, text: "140W 고속 충전을 지원합니다.", duration: 3.0)
            ]
        )
    }

    func testDecodesTranslationPayload() throws {
        let payload = try TranslationService.decode("{\"translations\":[\"This is 46 dollars.\",\"It supports 140W.\"]}")
        XCTAssertEqual(payload.translations.count, 2)
        XCTAssertEqual(payload.translations.first, "This is 46 dollars.")
    }

    func testDecodesPayloadWrappedInCodeFences() throws {
        let payload = try TranslationService.decode("```json\n{\"translations\":[\"Hello\"]}\n```")
        XCTAssertEqual(payload.translations, ["Hello"])
    }

    func testRejectsPayloadWithMissingTranslations() {
        XCTAssertThrowsError(try TranslationService.decode("{\"result\":[\"Hello\"]}"))
    }

    func testRevertRestoresOriginalWordingAndVoice() {
        let model = makeModel()
        var project = makeProject()
        let sceneID = project.scenes[0].id
        project.scenes[0].originalText = project.scenes[0].text
        project.scenes[0].text = "This is 46 dollars."
        project.translationTarget = "en"
        model.project = project

        XCTAssertEqual(model.project?.dubbingLanguage, "English")
        XCTAssertEqual(model.voiceConfiguration.language, "English")

        model.revertSceneTranslation(sceneID)

        XCTAssertEqual(model.project?.scenes[0].text, "이거 46달러라고요.")
        XCTAssertNil(model.project?.scenes[0].originalText)
        XCTAssertNil(model.project?.translationTarget)
        XCTAssertNil(model.project?.dubbingLanguage)
    }

    func testRevertAllRestoresEveryScene() {
        let model = makeModel()
        var project = makeProject()
        for index in project.scenes.indices {
            project.scenes[index].originalText = project.scenes[index].text
            project.scenes[index].text = "Translated line \(index)"
        }
        project.translationTarget = "en"
        model.project = project

        model.revertAllTranslations()

        XCTAssertEqual(model.project?.scenes[0].text, "이거 46달러라고요.")
        XCTAssertEqual(model.project?.scenes[1].text, "140W 고속 충전을 지원합니다.")
        XCTAssertTrue(model.project?.scenes.allSatisfy { $0.originalText == nil } ?? false)
        XCTAssertNil(model.project?.translationTarget)
    }

    func testTranslationTargetSurvivesProjectEncoding() throws {
        var project = makeProject()
        project.scenes[0].originalText = "이거 46달러라고요."
        project.scenes[0].text = "This is 46 dollars."
        project.translationTarget = "en"

        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)

        XCTAssertEqual(decoded.translationTarget, "en")
        XCTAssertEqual(decoded.scenes[0].originalText, "이거 46달러라고요.")
        XCTAssertEqual(decoded.dubbingLanguage, "English")
    }

    func testLegacyProjectWithoutTranslationFieldsDecodes() throws {
        // A project written before the dubbing fields exist has no
        // `translationTarget` and no `originalText` keys at all.
        var project = makeProject()
        project.translationTarget = nil
        let data = try JSONEncoder().encode(project)
        let json = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("translationTarget"))
        XCTAssertFalse(json.contains("originalText"))

        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertNil(decoded.translationTarget)
        XCTAssertNil(decoded.dubbingLanguage)
        XCTAssertTrue(decoded.scenes.allSatisfy { $0.originalText == nil })
    }

    func testVoiceConfigurationUsesDubbingLanguage() {
        let settings = AppSettings()
        let override = TTSService.configuration(settings: settings, language: .ko, voiceLanguageOverride: "English")
        XCTAssertEqual(override.language, "English")
        XCTAssertEqual(override.resolvedQwenLanguage, "English")

        let plain = TTSService.configuration(settings: settings, language: .ko)
        XCTAssertEqual(plain.language, "Korean")
    }

    // MARK: In-flight translation guards

    private func makeModel(translate: @escaping AppModel.TranslationHandler) -> AppModel {
        AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("GadgetCutTranslate-\(UUID().uuidString)", isDirectory: true)),
            translate: translate
        )
    }

    func testOverlappingTranslationOnlyAppliesTheLatestRequest() async throws {
        let gate = AsyncGate()
        let calls = CallCounter()
        let model = makeModel { scenes, target, _, _ in
            let call = calls.next()
            if call == 1 {
                gate.markStarted()
                await gate.waitForRelease()
                return Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, "stale \(target.rawValue)") })
            }
            return Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, "fresh \(target.rawValue)") })
        }
        model.project = makeProject()

        let first = Task { await model.translateScenes(to: .english) }
        await gate.waitUntilStarted()
        await model.translateScenes(to: .korean)
        gate.open()
        await first.value

        let project = try XCTUnwrap(model.project)
        XCTAssertEqual(project.translationTarget, "ko")
        XCTAssertTrue(project.scenes.allSatisfy { $0.text == "fresh ko" })
        XCTAssertEqual(model.translationPhase, .idle)
    }

    func testTranslationDoesNotApplyAfterProjectSwap() async throws {
        let gate = AsyncGate()
        let model = makeModel { scenes, _, _, _ in
            gate.markStarted()
            await gate.waitForRelease()
            return Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, "translated") })
        }
        model.project = makeProject()
        let task = Task { await model.translateScenes(to: .english) }
        await gate.waitUntilStarted()

        let replacement = Project(
            title: "Other project",
            products: [],
            scenes: [Scene(kind: .hook, text: "다른 프로젝트", duration: 2)]
        )
        model.project = replacement
        gate.open()
        await task.value

        XCTAssertEqual(model.project?.id, replacement.id)
        XCTAssertEqual(model.project?.scenes.first?.text, "다른 프로젝트")
        XCTAssertNil(model.project?.translationTarget)
        XCTAssertEqual(model.translationPhase, .idle)
    }

    func testTranslationSkipsSceneEditedWhileRequestIsInFlight() async throws {
        let gate = AsyncGate()
        let model = makeModel { scenes, _, _, _ in
            gate.markStarted()
            await gate.waitForRelease()
            return Dictionary(uniqueKeysWithValues: scenes.enumerated().map { index, scene in
                (scene.id, "Translated \(index)")
            })
        }
        let project = makeProject()
        let firstSceneID = project.scenes[0].id
        model.project = project
        let task = Task { await model.translateScenes(to: .english) }
        await gate.waitUntilStarted()

        model.updateSceneText(firstSceneID, text: "사용자가 고친 문장")
        gate.open()
        await task.value

        let live = try XCTUnwrap(model.project)
        XCTAssertEqual(live.scenes[0].text, "사용자가 고친 문장")
        XCTAssertNil(live.scenes[0].originalText)
        XCTAssertEqual(live.scenes[1].text, "Translated 1")
        XCTAssertEqual(live.scenes[1].originalText, "140W 고속 충전을 지원합니다.")
        XCTAssertEqual(live.translationTarget, "en")
    }

    func testFailedTranslationKeepsProjectAndReportsFailure() async throws {
        let model = makeModel { _, _, _, _ in
            throw AppError(.net, 5, messageKey: "error.net.translate", detail: "boom")
        }
        let project = makeProject()
        model.project = project

        await model.translateScenes(to: .english)

        XCTAssertEqual(model.project?.id, project.id)
        XCTAssertEqual(model.project?.scenes.map(\.text), project.scenes.map(\.text))
        XCTAssertNil(model.project?.translationTarget)
        XCTAssertEqual(model.translationPhase, .failed("boom"))
    }

    func testFailedTranslationAfterProjectSwapResetsPhase() async throws {
        let gate = AsyncGate()
        let model = makeModel { _, _, _, _ in
            gate.markStarted()
            await gate.waitForRelease()
            throw AppError(.net, 5, messageKey: "error.net.translate", detail: "boom")
        }
        model.project = makeProject()
        let task = Task { await model.translateScenes(to: .english) }
        await gate.waitUntilStarted()

        let replacement = Project(
            title: "Other",
            products: [],
            scenes: [Scene(kind: .hook, text: "other", duration: 2)]
        )
        model.project = replacement
        gate.open()
        await task.value

        XCTAssertEqual(model.translationPhase, .idle)
        XCTAssertNil(model.project?.translationTarget)
    }

    func testPronunciationDictionaryOnlyAppliesToKorean() {
        XCTAssertTrue("가젯 컷 140W".containsHangul)
        XCTAssertFalse("This is a 140W charger".containsHangul)

        let entries = PronunciationDictionary.defaults
        let korean = PronunciationDictionary.apply("가젯컷 충전기", entries: entries)
        let english = PronunciationDictionary.apply("가젯컷 충전기", entries: entries)
        XCTAssertNotNil(korean)
        XCTAssertNotNil(english)
        XCTAssertFalse("This is a gadget charger".containsHangul)
    }
}
