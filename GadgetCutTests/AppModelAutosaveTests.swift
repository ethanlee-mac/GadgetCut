import XCTest
@testable import GadgetCut

/// Verifies the AppModel wiring around `AutosaveStore`: edits are written after
/// the debounce. Launch restore is gone: the library window is the entry point,
/// so a fresh model always starts empty. The store itself is covered by
/// `AutosaveStoreTests`.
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

    func testEditWritesAutosaveSnapshot() throws {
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

        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.title, "Autosave restore")
        XCTAssertEqual(restored.scenes.count, 1)
        XCTAssertEqual(restored.aspect, .portrait)

        // The library is the entry point now: a new window does not silently
        // reopen the last snapshot.
        let second = makeModel(store: store)
        XCTAssertNil(second.project)
        XCTAssertEqual(second.step, .importStep)
    }

    func testRoundupProductsAndSceneOwnershipSurviveAutosave() throws {
        let store = AutosaveStore(directory: directory)
        let first = makeModel(store: store)
        let alpha = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "Alpha",
            images: ["https://example.com/a.jpg"],
            features: ["A"],
            videos: []
        ))
        let beta = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "Beta",
            images: ["https://example.com/b.jpg"],
            features: ["B"],
            videos: []
        ))
        let project = Project(
            title: "Top 2 gadgets",
            products: [alpha, beta],
            scenes: [
                Scene(productID: alpha.id, kind: .hook, text: "1위, Alpha", keyword: nil, mediaID: alpha.media.first?.id, duration: 3),
                Scene(productID: beta.id, kind: .hook, text: "2위, Beta", keyword: nil, mediaID: beta.media.first?.id, duration: 3)
            ]
        )
        first.project = project

        XCTAssertTrue(waitForFile(directory.appendingPathComponent("project.json"), timeout: 5))
        let restored = try XCTUnwrap(store.load())

        XCTAssertEqual(restored.products.count, 2)
        XCTAssertEqual(restored.scenes.map(\.productID), [alpha.id, beta.id])
    }

    /// Deleting every scene is an edit like any other. The snapshot must record
    /// it, otherwise reopening the package restores the deleted scenes from an
    /// older autosave.
    func testDeletingEverySceneIsAutosaved() throws {
        let store = AutosaveStore()
        let model = makeModel(store: store)
        let package = directory.appendingPathComponent("Scenes.gadgetcut", isDirectory: true)
        try ProjectStore().save(
            Project(
                title: "Scenes",
                products: [],
                scenes: [Scene(kind: .hook, text: "한 장면", duration: 2)]
            ),
            to: package
        )

        model.openProject(from: package)
        XCTAssertEqual(model.project?.scenes.count, 1)

        var emptied = try XCTUnwrap(model.project)
        emptied.scenes = []
        model.project = emptied
        model.flushAutosave()

        let snapshot = try XCTUnwrap(store.load())
        XCTAssertTrue(snapshot.scenes.isEmpty)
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

    func testFlushWritesImmediatelyBeforeDebounce() throws {
        let store = AutosaveStore(directory: directory)
        let model = makeModel(store: store)
        model.project = Project(
            title: "Flush",
            products: [],
            scenes: [Scene(kind: .hook, text: "close window", duration: 2)]
        )

        model.flushAutosave()

        let snapshot = directory.appendingPathComponent("project.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshot.path))
        XCTAssertEqual(try XCTUnwrap(store.load()).title, "Flush")
    }

    /// Rapid edits before the debounce fires must flush the newest snapshot,
    /// not an earlier queued one.
    func testFlushWritesLatestSnapshotAfterRapidEdits() throws {
        let store = AutosaveStore(directory: directory)
        let model = makeModel(store: store)
        var project = Project(
            title: "First",
            products: [],
            scenes: [Scene(kind: .hook, text: "first", duration: 2)]
        )
        model.project = project
        project.title = "Second"
        project.scenes[0].text = "second"
        model.project = project

        model.flushAutosave()

        let snapshot = try XCTUnwrap(store.load())
        XCTAssertEqual(snapshot.title, "Second")
        XCTAssertEqual(snapshot.scenes.first?.text, "second")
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
