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

    /// A finished export must stay visible after the queue goes idle: the
    /// progress banner used to vanish at 100% with no trace of the result.
    func testFinishedExportIsRememberedAfterQueueGoesIdle() async throws {
        let package = directory.appendingPathComponent("Done.gadgetcut", isDirectory: true)
        let project = Project(title: "Done", products: [], scenes: [])
        try ProjectStore().save(project, to: package)

        let coordinator = ExportCoordinator()
        coordinator.exportAction = { _, _, _, _, progress in
            progress(1, "done")
            return ExportService.Result(
                urls: [],
                sidecars: [],
                sceneDurations: [:],
                usedFallbackVoice: false,
                totalDuration: 1
            )
        }
        let state = AppState(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            exportCoordinator: coordinator
        )

        coordinator.enqueue(
            project: project,
            projectURL: package,
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        for _ in 0..<100 where state.recentFinishedExport == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        XCTAssertNil(state.activeExportJob, "the queue is idle")
        XCTAssertEqual(state.recentFinishedExport?.state, .done)
        XCTAssertEqual(state.recentFinishedExport?.title, "Done")
    }

    // MARK: Product link

    func testFocusedProductLinkFollowsSelectionAndAcceptsOnlyWebURLs() throws {
        var firstSource = PickPayload(title: "First")
        firstSource.url = "https://short.example/first"
        firstSource.originalUrl = "https://www.example.com/product/first"
        let first = PickImportService.makeProduct(from: firstSource)

        var secondSource = PickPayload(title: "Second")
        secondSource.originalUrl = "https://www.example.com/product/second"
        let second = PickImportService.makeProduct(from: secondSource)

        var brokenSource = PickPayload(title: "Broken")
        brokenSource.originalUrl = "javascript:alert(1)"
        let broken = PickImportService.makeProduct(from: brokenSource)

        let firstScene = Scene(productID: first.id, kind: .hook, text: "first", duration: 3)
        let secondScene = Scene(productID: second.id, kind: .feature, text: "second", duration: 3)
        let model = makeModel()
        model.step = .importStep
        model.project = Project(
            title: "Roundup",
            products: [first, second, broken],
            scenes: [firstScene, secondScene]
        )

        model.selectedImportProductID = first.id
        XCTAssertEqual(model.focusedProductLinkURL?.absoluteString, "https://www.example.com/product/first")
        model.selectedImportProductID = second.id
        XCTAssertEqual(model.focusedProductLinkURL?.absoluteString, "https://www.example.com/product/second")
        model.selectedImportProductID = broken.id
        XCTAssertNil(model.focusedProductLinkURL)

        model.step = .compose
        model.selectedSceneID = secondScene.id
        XCTAssertEqual(model.focusedProductLinkURL?.absoluteString, "https://www.example.com/product/second")
        model.selectedSceneID = firstScene.id
        XCTAssertEqual(model.focusedProductLinkURL?.absoluteString, "https://www.example.com/product/first")
    }

    func testFocusedProductLinkIsNilWithoutProject() {
        let model = makeModel()
        XCTAssertNil(model.focusedProduct)
        XCTAssertNil(model.focusedProductLinkURL)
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
