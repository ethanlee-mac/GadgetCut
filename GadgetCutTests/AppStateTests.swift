import XCTest
@testable import GadgetCut

@MainActor
final class AppStateTests: XCTestCase {
    private var directory: URL!
    private var app: AppState!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutAppState-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        app = AppState(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            exportCoordinator: ExportCoordinator()
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSessionRegistrationTracksOpenProjectWithoutMutatingOnCount() throws {
        let package = directory.appendingPathComponent("Open.gadgetcut", isDirectory: true)
        try ProjectStore().save(Project(title: "Open", products: [], scenes: []), to: package)

        let model = makeModel()
        app.register(model)
        model.openProject(from: package)

        XCTAssertEqual(app.openSessionCount, 1)
        XCTAssertEqual(app.openSessionCount, 1, "the getter must not prune the session list")
        XCTAssertTrue(app.isProjectOpen(package))
        XCTAssertTrue(app.session(forProject: package) === model)
        XCTAssertTrue(app.activeSession === model)

        app.unregister(model)
        XCTAssertEqual(app.openSessionCount, 0)
        XCTAssertFalse(app.isProjectOpen(package))
        XCTAssertNil(app.activeSession)
    }

    func testExportingProjectIsReportedWhileQueued() throws {
        let package = directory.appendingPathComponent("Queued.gadgetcut", isDirectory: true)
        let project = Project(title: "Queued", products: [], scenes: [])
        try ProjectStore().save(project, to: package)

        app.exportCoordinator.autoStart = false
        app.exportCoordinator.enqueue(
            project: project,
            projectURL: package,
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        XCTAssertTrue(app.isProjectExporting(package))
        app.exportCoordinator.clearFinished()
        XCTAssertTrue(app.isProjectExporting(package), "a queued job is still active")
    }

    // MARK: Helpers

    private func makeModel() -> AppModel {
        AppModel(
            settingsStore: app.settingsStore,
            mediaLibrary: app.mediaLibrary,
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: directory.appendingPathComponent("autosave", isDirectory: true)),
            exportCoordinator: app.exportCoordinator,
            library: ProjectLibrary(root: directory),
            tts: app.tts
        )
    }
}
