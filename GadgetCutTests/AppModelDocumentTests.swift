import XCTest
@testable import GadgetCut

/// One window owns one document. Opening a package must restore the document
/// state (ratio, step, source) and must not keep anything from the project that
/// was shown before.
@MainActor
final class AppModelDocumentTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutDocument-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Helpers

    private func makeModel() -> AppModel {
        AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: directory.appendingPathComponent("autosave", isDirectory: true)),
            library: ProjectLibrary(root: directory)
        )
    }

    private func makePackage(_ title: String, aspect: Aspect, scenes: [Scene] = []) throws -> URL {
        let url = directory.appendingPathComponent("\(title).gadgetcut", isDirectory: true)
        var project = Project(title: title, products: [], scenes: scenes)
        project.aspect = aspect
        try ProjectStore().save(project, to: url)
        return url
    }

    // MARK: Tests

    func testOpenProjectRestoresAspectAndResetsTransientState() throws {
        let model = makeModel()
        model.step = .finish
        model.exportAspectChoice = .both
        model.sourceName = "이전 문서"
        let url = try makePackage(
            "세로 프로젝트",
            aspect: .portrait,
            scenes: [Scene(kind: .hook, text: "세로 영상", duration: 2)]
        )

        model.openProject(from: url)

        XCTAssertEqual(model.aspect, .portrait)
        XCTAssertEqual(model.project?.aspect, .portrait)
        XCTAssertEqual(model.step, .compose)
        XCTAssertEqual(model.projectURL, url)
        XCTAssertEqual(model.exportAspectChoice, .current)
        XCTAssertEqual(model.sourceName, "세로 프로젝트")
        XCTAssertNil(model.sourceURL)
        XCTAssertNil(model.report)
        XCTAssertEqual(model.importPhase, .ready)
        XCTAssertEqual(model.playhead, 0)
    }

    func testSwitchingProjectsDoesNotKeepThePreviousAspect() throws {
        let model = makeModel()
        let wide = try makePackage("가로", aspect: .landscape)
        let tall = try makePackage("세로", aspect: .portrait)

        model.openProject(from: wide)
        XCTAssertEqual(model.aspect, .landscape)

        model.openProject(from: tall)
        XCTAssertEqual(model.aspect, .portrait)
        XCTAssertEqual(model.project?.title, "세로")
        XCTAssertEqual(model.projectURL, tall)
    }

    func testAspectChangeIsStoredOnTheProject() {
        let model = makeModel()
        model.project = Project(title: "비율", products: [], scenes: [Scene(kind: .hook, text: "t", duration: 2)])

        model.aspect = .portrait
        XCTAssertEqual(model.project?.aspect, .portrait)

        model.aspect = .landscape
        XCTAssertEqual(model.project?.aspect, .landscape)
    }

    func testResetToEmptyDetachesThePackageAndRestoresLandscape() throws {
        let model = makeModel()
        let url = try makePackage("정리", aspect: .portrait, scenes: [Scene(kind: .hook, text: "t", duration: 2)])
        model.openProject(from: url)

        model.resetToEmpty()

        XCTAssertNil(model.project)
        XCTAssertNil(model.projectURL)
        XCTAssertEqual(model.aspect, .landscape)
        XCTAssertEqual(model.step, .importStep)
        XCTAssertEqual(model.importPhase, .empty)
        XCTAssertNil(model.sourceName)
    }
}
