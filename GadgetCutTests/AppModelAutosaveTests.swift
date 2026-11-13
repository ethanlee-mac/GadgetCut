import XCTest
@testable import GadgetCut

/// Verifies the AppModel wiring around `AutosaveStore`: edits are written after
/// the debounce, and a fresh model restores the last project instead of opening
/// empty. The store itself is covered by `AutosaveStoreTests`.
@MainActor
final class AppModelAutosaveTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutAppAutosave-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testEditAutosavesAndFreshModelRestores() throws {
        let store = AutosaveStore(directory: directory)
        let first = makeModel(store: store)
        XCTAssertNil(first.project)

        var project = Project(
            title: "Autosave restore",
            products: [],
            scenes: [Scene(kind: .hook, text: "자동 저장 복원 테스트", duration: 2.5)]
        )
        project.aspect = .portrait
        first.project = project

        let snapshot = directory.appendingPathComponent("project.json")
        XCTAssertTrue(
            waitForFile(snapshot, timeout: 5),
            "autosave snapshot was not written after the debounce"
        )

        let second = makeModel(store: store)
        XCTAssertEqual(second.project?.title, "Autosave restore")
        XCTAssertEqual(second.project?.scenes.count, 1)
        XCTAssertEqual(second.step, .compose)
        XCTAssertEqual(second.aspect, .portrait)
        XCTAssertEqual(second.selectedSceneID, project.scenes.first?.id)
    }

    func testEmptyProjectIsNotAutosaved() throws {
        let store = AutosaveStore(directory: directory)
        let model = makeModel(store: store)
        model.project = Project(title: "Empty", products: [], scenes: [])

        XCTAssertFalse(
            waitForFile(directory.appendingPathComponent("project.json"), timeout: 2.5),
            "a project without scenes must not be persisted"
        )
    }

    // MARK: Helpers

    private func makeModel(store: AutosaveStore) -> AppModel {
        AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: store
        )
    }

    /// The debounce runs on `RunLoop.main`; spin it instead of sleeping so the
    /// timer actually fires inside the test process.
    private func waitForFile(_ url: URL, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return FileManager.default.fileExists(atPath: url.path)
    }
}
