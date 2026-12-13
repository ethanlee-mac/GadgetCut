import XCTest
@testable import GadgetCut

/// Locks the contract between the editor preview and the export.
///
/// Both sides read `SceneTiming`, `FilmTimeline` and `TimelineBuilder`; if any
/// of them changes alone, the user hears one delivery and exports another.
/// These tests are the guard rail for that, not a test of TTS itself.
final class SceneTimingTests: XCTestCase {
    private func scene(
        _ text: String,
        duration: Double = 2.2,
        kind: SceneKind = .feature
    ) -> Scene {
        Scene(kind: kind, text: text, keyword: nil, mediaID: nil, duration: duration)
    }

    private func makeProject(scenes: [Scene], title: String = "Test Film") -> Project {
        Project(title: title, products: [], scenes: scenes)
    }

    private var configuration: TTSService.Configuration {
        TTSService.Configuration(
            modelPath: "",
            venvPath: "",
            refAudioPath: "",
            refTextPath: "",
            language: "Korean",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
    }

    // MARK: Length rules

    func testNarrationAddsTailAir() {
        XCTAssertEqual(SceneTiming.narration(audioDuration: 3.0), 3.35, accuracy: 0.0001)
        XCTAssertEqual(SceneTiming.narration(audioDuration: 0.0), SceneTiming.minimumScene, accuracy: 0.0001)
    }

    func testNarrationFloorsShortLines() {
        // A one-word line would otherwise flash for a quarter second.
        XCTAssertEqual(SceneTiming.narration(audioDuration: 0.2), SceneTiming.minimumScene, accuracy: 0.0001)
    }

    func testFallbackKeepsEditedLength() {
        XCTAssertEqual(SceneTiming.fallback(estimated: 4.2), 4.2, accuracy: 0.0001)
        XCTAssertEqual(SceneTiming.fallback(estimated: 0.3), SceneTiming.minimumScene, accuracy: 0.0001)
    }

    func testSilentSceneFloor() {
        XCTAssertEqual(SceneTiming.silent(sceneDuration: 2.5), 2.5, accuracy: 0.0001)
        XCTAssertEqual(SceneTiming.silent(sceneDuration: 0.1), SceneTiming.silentSceneFloor, accuracy: 0.0001)
    }

    // MARK: Film cards

    func testCardsWrapScriptScenesInOrder() {
        let script = [scene("one"), scene("two", kind: .price), scene("three", kind: .cta)]
        let film = FilmTimeline.makeScenes(
            project: makeProject(scenes: script),
            durations: [:],
            includeCards: true,
            language: .en
        )

        XCTAssertEqual(film.count, script.count + 2)
        XCTAssertEqual(film.first?.kind, .intro)
        XCTAssertEqual(film.last?.kind, .outro)
        XCTAssertEqual(Array(film.dropFirst().dropLast()).map(\.text), script.map(\.text))
        XCTAssertEqual(film.first?.duration ?? 0, SceneTiming.introDuration, accuracy: 0.0001)
        XCTAssertEqual(film.last?.duration ?? 0, SceneTiming.outroDuration, accuracy: 0.0001)
        XCTAssertEqual(film.first?.transition, .fade)
        XCTAssertEqual(film.last?.transition, .fade)
        XCTAssertTrue(film.allSatisfy { FilmTimeline.isCard($0) == ($0.kind == .intro || $0.kind == .outro) })
    }

    func testCardsCanBeExcluded() {
        let script = [scene("one"), scene("two")]
        let film = FilmTimeline.makeScenes(
            project: makeProject(scenes: script),
            durations: [:],
            includeCards: false,
            language: .ko
        )
        XCTAssertEqual(film.map(\.id), script.map(\.id))
        XCTAssertFalse(film.contains { FilmTimeline.isCard($0) })
    }

    func testMeasuredDurationReplacesEstimate() {
        let script = [scene("one", duration: 2.2), scene("two", duration: 2.2)]
        var durations: [UUID: Double] = [:]
        durations[script[0].id] = 6.4
        let film = FilmTimeline.makeScenes(
            project: makeProject(scenes: script),
            durations: durations,
            includeCards: false,
            language: .en
        )
        XCTAssertEqual(film[0].duration, 6.4, accuracy: 0.0001)
        // Unmeasured scenes keep the length the editor stored.
        XCTAssertEqual(film[1].duration, 2.2, accuracy: 0.0001)
    }

    // MARK: Preview == export

    /// Export measures each sentence, stores the result, then builds the film.
    /// The preview has to land on the same frame with the same numbers.
    func testPreviewAndExportAgreeOnMeasuredCuts() {
        let script = [scene("hook line", duration: 2.4), scene("first feature"), scene("second feature")]
        let project = makeProject(scenes: script)
        let measured = [1.4, 3.2, 2.05]
        var durations: [UUID: Double] = [:]
        for (index, scene) in script.enumerated() {
            durations[scene.id] = SceneTiming.narration(audioDuration: measured[index])
        }

        let settings = AppSettings()
        let exportTimeline = TimelineBuilder.build(
            scenes: FilmTimeline.makeScenes(
                project: project,
                durations: durations,
                includeCards: settings.useIntroOutro,
                language: .en
            )
        )

        // The preview reads stored lengths through `estimateDurations`, so put
        // the measured numbers back on the scenes the way a voice pass does.
        var measuredProject = project
        for index in measuredProject.scenes.indices {
            let id = measuredProject.scenes[index].id
            if let duration = durations[id] {
                measuredProject.scenes[index].duration = duration
            }
        }
        let previewTimeline = PreviewTimeline.timeline(
            project: measuredProject,
            settings: settings,
            language: .en,
            configuration: configuration,
            tts: TTSService(),
            measured: false
        )

        XCTAssertEqual(previewTimeline.scenes.count, exportTimeline.scenes.count)
        for (preview, export) in zip(previewTimeline.scenes, exportTimeline.scenes) {
            XCTAssertEqual(preview.start, export.start, accuracy: 0.0001)
            XCTAssertEqual(preview.end, export.end, accuracy: 0.0001)
            XCTAssertEqual(preview.scene.kind, export.scene.kind)
            XCTAssertEqual(preview.scene.text, export.scene.text)
        }
        XCTAssertEqual(previewTimeline.totalDuration, exportTimeline.totalDuration, accuracy: 0.0001)
    }

    func testCardsKeepTheirFixedLengthInPreviewDurations() {
        let intro = scene("Brand", duration: 9.0, kind: .intro)
        let outro = scene("Buy now", duration: 9.0, kind: .outro)
        let durations = PreviewTimeline.durations(
            scenes: [intro, outro],
            configuration: configuration,
            tts: TTSService()
        )
        XCTAssertEqual(durations[intro.id] ?? 0, 9.0, accuracy: 0.0001)
        XCTAssertEqual(durations[outro.id] ?? 0, 9.0, accuracy: 0.0001)
    }

    func testUncachedLineFallsBackToTheEstimate() {
        let unknown = scene("uncached-\(UUID().uuidString)")
        let durations = PreviewTimeline.durations(
            scenes: [unknown],
            configuration: configuration,
            tts: TTSService()
        )
        XCTAssertEqual(
            durations[unknown.id] ?? 0,
            SceneTiming.fallback(estimated: unknown.estimatedDuration),
            accuracy: 0.0001
        )
    }

    // MARK: Recompute trigger

    func testSignatureTracksWhatChangesTheFilm() {
        var project = self.makeProject(scenes: [scene("one"), scene("two")], title: "Film")
        let settings = AppSettings()
        let base = PreviewTimeline.signature(project: project, settings: settings, language: .en)

        XCTAssertEqual(base, PreviewTimeline.signature(project: project, settings: settings, language: .en))

        project.scenes[0].text = "one, edited"
        let editedText = PreviewTimeline.signature(project: project, settings: settings, language: .en)
        XCTAssertNotEqual(base, editedText)

        project.scenes[0].duration = 7.0
        let editedLength = PreviewTimeline.signature(project: project, settings: settings, language: .en)
        XCTAssertNotEqual(editedText, editedLength)

        project.title = "Another Film"
        let editedTitle = PreviewTimeline.signature(project: project, settings: settings, language: .en)
        XCTAssertNotEqual(editedLength, editedTitle)

        var noCards = settings
        noCards.useIntroOutro = false
        let cardsOff = PreviewTimeline.signature(project: project, settings: noCards, language: .en)
        XCTAssertNotEqual(editedTitle, cardsOff)
    }
}
