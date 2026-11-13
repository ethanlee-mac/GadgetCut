import XCTest
@testable import GadgetCut

final class SubtitlePresetTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutSubtitlePreset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testStoreRoundTripKeepsBothRatios() throws {
        var subtitle = SubtitleSettings()
        var landscape = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .landscape)
        landscape.fontSize = 66
        landscape.outlineWidth = 9
        landscape.keywordHex = "#FF3B30"
        subtitle.setStyle(landscape, for: .landscape)
        var portrait = SubtitleStyle.preset(StylePreset.shortPunch.id, aspect: .portrait)
        portrait.fontSize = 81
        portrait.alignment = "left"
        subtitle.setStyle(portrait, for: .portrait)
        subtitle.setPosition(SubtitlePosition(x: 0.4, y: 0.7), for: .landscape)
        subtitle.setPosition(SubtitlePosition(x: 0.5, y: 0.6), for: .portrait)

        let store = SubtitlePresetStore(directory: directory)
        let preset = SubtitlePreset(name: "채널 기본", subtitle: subtitle)
        try store.save([preset])

        let loaded = store.load()
        XCTAssertEqual(loaded.count, 1)
        let restored = try XCTUnwrap(loaded.first)
        XCTAssertEqual(restored.name, "채널 기본")
        XCTAssertEqual(restored.style(for: .landscape).fontSize, 66)
        XCTAssertEqual(restored.style(for: .landscape).outlineWidth, 9)
        XCTAssertEqual(restored.style(for: .landscape).keywordHex, "#FF3B30")
        XCTAssertEqual(restored.style(for: .portrait).fontSize, 81)
        XCTAssertEqual(restored.style(for: .portrait).alignment, "left")
        XCTAssertEqual(restored.position(for: .landscape).x, 0.4, accuracy: 0.0001)
        XCTAssertEqual(restored.position(for: .portrait).y, 0.6, accuracy: 0.0001)
    }

    func testSharedFileRequiresSchemaAndSanitizesValues() throws {
        var style = SubtitleStyle()
        style.fontSize = 900
        style.outlineWidth = 99
        style.maxWidthRatio = 3
        let preset = SubtitlePreset(
            name: "  Imported  ",
            styles: ["169": style, "916": style],
            positions: ["169": SubtitlePosition(x: -4, y: 9), "916": SubtitlePosition(x: 0.5, y: 0.8)]
        )
        let data = try SubtitlePresetStore.encodeShared(preset)
        let decoded = try SubtitlePresetStore.decodeShared(data)
        XCTAssertEqual(decoded.name, "Imported")
        XCTAssertEqual(decoded.style(for: .landscape).fontSize, 200)
        XCTAssertEqual(decoded.style(for: .landscape).outlineWidth, 30)
        XCTAssertEqual(decoded.style(for: .landscape).maxWidthRatio, 1.0)
        XCTAssertEqual(decoded.position(for: .landscape).x, 0.08, accuracy: 0.0001)
        XCTAssertEqual(decoded.position(for: .landscape).y, 0.94, accuracy: 0.0001)

        let wrongSchema = Data(#"{"schema":"other","name":"x","id":"1","createdAt":"2026-11-14T00:00:00Z","styles":{},"positions":{}}"#.utf8)
        XCTAssertThrowsError(try SubtitlePresetStore.decodeShared(wrongSchema))
    }

    @MainActor
    func testSaveApplyDeleteThroughAppModel() throws {
        let presetStore = SubtitlePresetStore(directory: directory)
        let model = makeModel(presetStore: presetStore)
        var project = Project(
            title: "Preset test",
            products: [],
            scenes: [Scene(kind: .hook, text: "자막 스타일 테스트", duration: 2.5)]
        )
        var landscape = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .landscape)
        landscape.fontSize = 77
        project.subtitle.setStyle(landscape, for: .landscape)
        var portrait = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        portrait.fontSize = 88
        project.subtitle.setStyle(portrait, for: .portrait)
        project.subtitle.setPosition(SubtitlePosition(x: 0.44, y: 0.72), for: .landscape)
        model.project = project

        let saved = try XCTUnwrap(model.saveCurrentSubtitlePreset(named: "  My Look  "))
        XCTAssertEqual(saved.name, "My Look")
        XCTAssertEqual(model.subtitlePresets.count, 1)

        model.updateSubtitleStyle { $0.fontSize = 40 }
        XCTAssertEqual(model.project?.subtitle.style(for: .landscape).fontSize, 40)

        model.applySubtitlePreset(saved.id)
        XCTAssertEqual(model.project?.subtitle.style(for: .landscape).fontSize, 77)
        XCTAssertEqual(model.project?.subtitle.style(for: .portrait).fontSize, 88)
        XCTAssertEqual(model.project?.subtitle.position(for: .landscape).x ?? 0, 0.44, accuracy: 0.0001)

        let restored = makeModel(presetStore: SubtitlePresetStore(directory: directory))
        XCTAssertEqual(restored.subtitlePresets.first?.name, "My Look")

        model.deleteSubtitlePreset(saved.id)
        XCTAssertTrue(model.subtitlePresets.isEmpty)
        XCTAssertTrue(SubtitlePresetStore(directory: directory).load().isEmpty)
    }

    @MainActor
    func testSavingSameNameUpdatesInsteadOfDuplicating() throws {
        let model = makeModel(presetStore: SubtitlePresetStore(directory: directory))
        model.project = Project(
            title: "Update test",
            products: [],
            scenes: [Scene(kind: .hook, text: "업데이트 테스트", duration: 2.0)]
        )
        let first = try XCTUnwrap(model.saveCurrentSubtitlePreset(named: "Look"))
        model.updateSubtitleStyle { $0.fontSize = 70 }
        let second = try XCTUnwrap(model.saveCurrentSubtitlePreset(named: "look"))

        XCTAssertEqual(model.subtitlePresets.count, 1)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(second.style(for: .landscape).fontSize, 70)
    }

    // MARK: Helpers

    @MainActor
    private func makeModel(presetStore: SubtitlePresetStore) -> AppModel {
        let autosave = AutosaveStore(
            directory: directory.appendingPathComponent("autosave-\(UUID().uuidString)", isDirectory: true)
        )
        return AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: autosave,
            subtitlePresetStore: presetStore
        )
    }
}