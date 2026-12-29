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

    func testEditedRatioKeepsItsScenesAndTheOtherRatioKeepsTheOriginal() {
        let model = makeModel()
        model.project = Project(
            title: "비율 분리",
            products: [],
            scenes: [Scene(kind: .hook, text: "가로 대본", duration: 2)]
        )

        model.aspect = .portrait
        XCTAssertEqual(model.project?.scenes.first?.text, "가로 대본", "a fresh project fills both ratios from one script")
        XCTAssertNil(model.project?.aspectContents, "merely opening the other ratio is not an edit")

        model.project?.scenes[0].text = "세로 대본"

        model.aspect = .landscape
        XCTAssertEqual(model.project?.scenes.first?.text, "가로 대본", "9:16 edits must not leak into 16:9")
        XCTAssertEqual(model.project?.aspectContents?[Aspect.portrait.rawValue]?.scenes.first?.text, "세로 대본")
        XCTAssertEqual(model.project?.aspectContents?[Aspect.landscape.rawValue]?.scenes.first?.text, "가로 대본")

        model.aspect = .portrait
        XCTAssertEqual(model.project?.scenes.first?.text, "세로 대본", "returning to 9:16 restores its own edit")
    }

    func testSwitchingRatiosWithoutEditsKeepsOneSharedScript() {
        let model = makeModel()
        model.project = Project(
            title: "공유 대본",
            products: [],
            scenes: [Scene(kind: .hook, text: "공유", duration: 2)]
        )

        for _ in 0..<3 {
            model.aspect = .portrait
            model.aspect = .landscape
        }

        XCTAssertNil(model.project?.aspectContents, "switching without edits must not fork the content")
        XCTAssertEqual(model.project?.scenes.first?.text, "공유")
    }

    func testRestartFromSourceRebuildsDocumentAndReusesDownloadedMedia() throws {
        let model = makeModel()
        let remote = "https://example.com/source-hero.jpg"
        var payload = TestFixtures.payload
        payload.images = [remote]
        payload.videos = []
        let raw = try JSONEncoder().encode(payload)

        let local = directory.appendingPathComponent("hero.jpg")
        try Data("hero".utf8).write(to: local)
        var asset = MediaAsset(remoteURL: remote, kind: .image)
        asset.localPath = local.path
        asset.status = .ready
        let project = Project(
            title: "Source",
            products: [Product(source: payload, media: [asset])],
            scenes: [Scene(kind: .hook, text: "old script", duration: 2)]
        )
        let package = directory.appendingPathComponent("Source.gadgetcut", isDirectory: true)
        try ProjectStore().save(project, to: package, sourcePick: raw)

        model.openProject(from: package)
        XCTAssertTrue(model.canRestartFromSource)
        let packagedPath = try XCTUnwrap(model.project?.products.first?.media.first?.localPath)

        model.restartFromSource()

        XCTAssertEqual(model.project?.scenes.count, 0, "the script must start over")
        XCTAssertEqual(model.step, .importStep)
        let media = try XCTUnwrap(model.project?.products.first?.media.first)
        XCTAssertEqual(media.localPath, packagedPath, "media already on disk must not be downloaded again")
        XCTAssertEqual(media.status, .ready)
        XCTAssertEqual(model.sourceName, "Source")
        XCTAssertTrue(model.canRestartFromSource)
    }

    func testInvalidJSONLeavesOpenProjectUntouched() throws {
        let model = makeModel()
        model.project = Project(
            title: "Keep",
            products: [],
            scenes: [Scene(kind: .hook, text: "keep me", duration: 2)]
        )
        model.step = .compose
        model.sourceName = "Existing source"
        let bad = directory.appendingPathComponent("broken.json")
        try Data("{broken".utf8).write(to: bad)

        model.openJSON(bad)

        XCTAssertEqual(model.project?.title, "Keep")
        XCTAssertEqual(model.project?.scenes.first?.text, "keep me")
        XCTAssertEqual(model.step, .compose)
        XCTAssertEqual(model.sourceName, "Existing source")
        XCTAssertNotNil(model.banner)
    }

    func testSaveProjectWritesPackageInBackground() async throws {
        let model = makeModel()
        let package = directory.appendingPathComponent("AsyncSave.gadgetcut", isDirectory: true)
        try ProjectStore().save(
            Project(title: "AsyncSave", products: [], scenes: []),
            to: package
        )
        model.openProject(from: package)
        var project = try XCTUnwrap(model.project)
        project.title = "AsyncSave Updated"
        project.scenes = [Scene(kind: .hook, text: "saved", duration: 2)]
        model.project = project

        model.saveProject()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if case .saved = model.saveState { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard case .saved = model.saveState else {
            XCTFail("save did not finish: \(model.saveState)")
            return
        }
        let loaded = try ProjectStore().load(from: package)
        XCTAssertEqual(loaded.title, "AsyncSave Updated")
        XCTAssertEqual(loaded.scenes.first?.text, "saved")
    }

    func testInvalidPayloadImportLeavesOpenProjectUntouched() {
        let model = makeModel()
        model.project = Project(
            title: "Keep",
            products: [],
            scenes: [Scene(kind: .hook, text: "keep me", duration: 2)]
        )
        model.step = .compose
        let invalid = PickPayload(v: 2, title: "", images: [], features: [], videos: [])

        model.importPayload(invalid, name: "bad.json")

        XCTAssertEqual(model.project?.title, "Keep")
        XCTAssertEqual(model.project?.scenes.first?.text, "keep me")
        XCTAssertEqual(model.step, .compose)
        XCTAssertNotNil(model.banner)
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

    // MARK: Async IO

    func testAsyncOpenProjectRestoresDocument() async throws {
        let model = makeModel()
        let url = try makePackage(
            "비동기 프로젝트",
            aspect: .portrait,
            scenes: [Scene(kind: .hook, text: "async open", duration: 2)]
        )

        await model.openProjectAsync(from: url)

        XCTAssertEqual(model.project?.title, "비동기 프로젝트")
        XCTAssertEqual(model.aspect, .portrait)
        XCTAssertEqual(model.projectURL, url)
        XCTAssertEqual(model.step, .compose)
        XCTAssertEqual(model.sourceName, "비동기 프로젝트")
    }

    func testAsyncOpenProjectFailureLeavesCurrentDocumentUntouched() async throws {
        let model = makeModel()
        let keep = try makePackage(
            "Keep",
            aspect: .landscape,
            scenes: [Scene(kind: .hook, text: "keep me", duration: 2)]
        )
        model.openProject(from: keep)
        let broken = directory.appendingPathComponent("Broken.gadgetcut", isDirectory: true)
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)

        await model.openProjectAsync(from: broken)

        XCTAssertEqual(model.project?.title, "Keep")
        XCTAssertEqual(model.projectURL, keep)
        XCTAssertNotNil(model.banner)
    }

    private func writePickJSON(_ payload: PickPayload, name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try JSONEncoder().encode(payload).write(to: url)
        return url
    }

    func testAsyncOpenJSONImportsFile() async throws {
        let model = makeModel()
        var payload = TestFixtures.payload
        payload.title = "Async Pick"
        payload.images = ["https://example.com/async-pick.jpg"]
        let url = try writePickJSON(payload, name: "pick.json")

        await model.openJSONAsync(url)

        XCTAssertEqual(model.sourceName, "pick.json")
        XCTAssertEqual(model.sourceURL, url)
        XCTAssertEqual(model.project?.products.count, 1)
        XCTAssertNotNil(model.project)
        XCTAssertTrue(model.hasSourcePick)
    }

    func testAsyncInvalidJSONLeavesOpenProjectUntouched() async throws {
        let model = makeModel()
        model.project = Project(
            title: "Keep",
            products: [],
            scenes: [Scene(kind: .hook, text: "keep me", duration: 2)]
        )
        model.step = .compose
        let bad = directory.appendingPathComponent("broken.json")
        try Data("{broken".utf8).write(to: bad)

        await model.openJSONAsync(bad)

        XCTAssertEqual(model.project?.title, "Keep")
        XCTAssertEqual(model.project?.scenes.first?.text, "keep me")
        XCTAssertEqual(model.step, .compose)
        XCTAssertNotNil(model.banner)
    }

    func testStaleAsyncOpenIsDiscardedWhenNewerRequestFinishesFirst() async throws {
        let model = makeModel()
        var firstPayload = TestFixtures.payload
        firstPayload.title = "First"
        var secondPayload = TestFixtures.payload
        secondPayload.title = "Second"
        let firstURL = try writePickJSON(firstPayload, name: "first.json")
        let secondURL = try writePickJSON(secondPayload, name: "second.json")

        let gate = PreloadGate()
        model.jsonPreloadBarrier = { url in
            if url == firstURL { await gate.block() }
        }

        let firstTask = Task { await model.openJSONAsync(firstURL) }
        await gate.waitUntilBlocked()
        await model.openJSONAsync(secondURL)
        XCTAssertEqual(model.sourceName, "second.json")
        XCTAssertEqual(model.sourceURL, secondURL)

        await gate.release()
        await firstTask.value

        XCTAssertEqual(model.sourceName, "second.json", "a late-finishing older open must not overwrite the newer one")
        XCTAssertEqual(model.sourceURL, secondURL)
    }
}

private actor PreloadGate {
    private var blocked = false
    private var releaseRequested = false
    private var blockedWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func block() async {
        blocked = true
        blockedWaiter?.resume()
        blockedWaiter = nil
        if releaseRequested { return }
        await withCheckedContinuation { continuation in
            releaseWaiter = continuation
        }
    }

    func waitUntilBlocked() async {
        if blocked { return }
        await withCheckedContinuation { continuation in
            blockedWaiter = continuation
        }
    }

    func release() {
        releaseRequested = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}
