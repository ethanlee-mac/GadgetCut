import XCTest
@testable import GadgetCut

/// Round-trip tests for the `.gadgetcut` package. These cover the bugs that
/// made repeated saves grow the package and drop intro/outro/BGM paths.
final class ProjectStoreTests: XCTestCase {
    private var root: URL!
    private let store = ProjectStore()
    private let manager = FileManager.default

    override func setUpWithError() throws {
        root = manager.temporaryDirectory
            .appendingPathComponent("GadgetCutProjectStore-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? manager.removeItem(at: root)
    }

    // MARK: Save / load

    func testSaveCopiesMediaAndLoadRebasesPaths() throws {
        let source = try write("hero.jpg", "hero bytes")
        let asset = MediaAsset(localPath: source.path, kind: .image)
        let project = Project(
            title: "Round trip",
            products: [Product(source: TestFixtures.payload, media: [asset])],
            scenes: []
        )
        let package = root.appendingPathComponent("Round trip.gadgetcut", isDirectory: true)

        try store.save(project, to: package)
        let loaded = try store.load(from: package)

        let packaged = try XCTUnwrap(loaded.products.first?.media.first?.localPath)
        XCTAssertTrue(packaged.hasPrefix(package.appendingPathComponent("media").path))
        XCTAssertEqual(try String(contentsOfFile: packaged, encoding: .utf8), "hero bytes")
    }

    /// Two assets in different `media/` subfolders can share a file name.
    /// Saving must not flatten both to `media/<name>` and make one overwrite
    /// the other on the next open.
    func testPackagedMediaPreservesRelativeSubdirectories() throws {
        let package = root.appendingPathComponent("Nested.gadgetcut", isDirectory: true)
        let mediaRoot = package.appendingPathComponent("media", isDirectory: true)
        let first = mediaRoot.appendingPathComponent("a/hero.jpg")
        let second = mediaRoot.appendingPathComponent("b/hero.jpg")
        try manager.createDirectory(at: first.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.createDirectory(at: second.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        let project = Project(
            title: "Nested",
            products: [Product(
                source: TestFixtures.payload,
                media: [
                    MediaAsset(localPath: first.path, kind: .image),
                    MediaAsset(localPath: second.path, kind: .image)
                ]
            )],
            scenes: []
        )

        try store.save(project, to: package)

        let json = try String(contentsOf: package.appendingPathComponent("project.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("media/a/hero.jpg"))
        XCTAssertTrue(json.contains("media/b/hero.jpg"))
        let loaded = try store.load(from: package)
        let media = try XCTUnwrap(loaded.products.first?.media)
        XCTAssertEqual(media.count, 2)
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(media[0].localPath), encoding: .utf8), "first")
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(media[1].localPath), encoding: .utf8), "second")
    }

    func testRepeatedSaveDoesNotDuplicatePackagedMedia() throws {
        let image = try write("hero.jpg", "hero")
        let video = try write("clip.mp4", "video")
        let intro = try write("intro.mp4", "intro")
        let outro = try write("outro.mp4", "outro")
        let bgm = try write("music.mp3", "music")
        let media = [
            MediaAsset(localPath: image.path, kind: .image),
            MediaAsset(localPath: video.path, kind: .video)
        ]
        var project = Project(
            title: "No duplicates",
            products: [Product(source: TestFixtures.payload, media: media)],
            scenes: []
        )
        project.intro = MediaAsset(localPath: intro.path, kind: .video)
        project.outro = MediaAsset(localPath: outro.path, kind: .video)
        project.bgm = BGMRef(path: bgm.path)
        let package = root.appendingPathComponent("No duplicates.gadgetcut", isDirectory: true)

        try store.save(project, to: package)
        let firstCount = try mediaFileNames(in: package).count
        XCTAssertEqual(firstCount, 5)

        // Opening and saving again must reuse `media/...` files instead of
        // copying each one under a new hash.
        let loaded = try store.load(from: package)
        try store.save(loaded, to: package)
        XCTAssertEqual(try mediaFileNames(in: package).count, firstCount)

        let twice = try store.load(from: package)
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(twice.intro?.localPath), encoding: .utf8), "intro")
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(twice.outro?.localPath), encoding: .utf8), "outro")
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(twice.bgm?.path), encoding: .utf8), "music")
    }

    func testIntroOutroAndBGMAreRelativeOnDiskAndAbsoluteInMemory() throws {
        let intro = try write("intro.mov", "intro")
        let outro = try write("outro.mov", "outro")
        let bgm = try write("music.m4a", "bgm")
        var project = Project(title: "Cards", products: [], scenes: [])
        project.intro = MediaAsset(localPath: intro.path, kind: .video)
        project.outro = MediaAsset(localPath: outro.path, kind: .video)
        project.bgm = BGMRef(path: bgm.path)
        let package = root.appendingPathComponent("Cards.gadgetcut", isDirectory: true)

        try store.save(project, to: package)
        let json = try String(contentsOf: package.appendingPathComponent("project.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("\"media/intro-"))
        XCTAssertTrue(json.contains("\"media/outro-"))
        XCTAssertTrue(json.contains("\"media/bgm-"))
        XCTAssertFalse(json.contains(root.path), "package JSON must not store absolute source paths")

        let loaded = try store.load(from: package)
        for path in [try XCTUnwrap(loaded.intro?.localPath), try XCTUnwrap(loaded.outro?.localPath), try XCTUnwrap(loaded.bgm?.path)] {
            XCTAssertTrue(path.hasPrefix("/"), "load must rebase paths for preview/export")
            XCTAssertTrue(manager.fileExists(atPath: path))
        }
    }

    func testAspectSnapshotsRoundTripTheirOwnIntroOutroAndBGM() throws {
        let wideIntro = try write("wide-intro.mp4", "wide intro")
        let tallIntro = try write("tall-intro.mp4", "tall intro")
        let tallOutro = try write("tall-outro.mp4", "tall outro")
        let tallBGM = try write("tall-music.mp3", "tall bgm")
        var project = Project(
            title: "Split package",
            products: [],
            scenes: [Scene(kind: .hook, text: "wide", duration: 2)]
        )
        project.aspect = .landscape
        project.intro = MediaAsset(localPath: wideIntro.path, kind: .video)
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(
                scenes: [Scene(kind: .hook, text: "tall", duration: 2)],
                intro: MediaAsset(localPath: tallIntro.path, kind: .video),
                outro: MediaAsset(localPath: tallOutro.path, kind: .video),
                bgm: BGMRef(path: tallBGM.path)
            )
        ]
        let package = root.appendingPathComponent("Split package.gadgetcut", isDirectory: true)

        try store.save(project, to: package)

        let json = try String(contentsOf: package.appendingPathComponent("project.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("\"media/\(Aspect.portrait.rawValue)-intro-"))
        XCTAssertTrue(json.contains("\"media/\(Aspect.portrait.rawValue)-outro-"))
        XCTAssertTrue(json.contains("\"media/\(Aspect.portrait.rawValue)-bgm-"))
        XCTAssertFalse(json.contains(root.path), "snapshots must not store absolute source paths")

        let loaded = try store.load(from: package)
        XCTAssertEqual(loaded.aspectContents?[Aspect.portrait.rawValue]?.scenes.first?.text, "tall")
        let intro = try XCTUnwrap(loaded.aspectContents?[Aspect.portrait.rawValue]?.intro?.localPath)
        let outro = try XCTUnwrap(loaded.aspectContents?[Aspect.portrait.rawValue]?.outro?.localPath)
        let bgm = try XCTUnwrap(loaded.aspectContents?[Aspect.portrait.rawValue]?.bgm?.path)
        XCTAssertEqual(try String(contentsOfFile: intro, encoding: .utf8), "tall intro")
        XCTAssertEqual(try String(contentsOfFile: outro, encoding: .utf8), "tall outro")
        XCTAssertEqual(try String(contentsOfFile: bgm, encoding: .utf8), "tall bgm")
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(loaded.intro?.localPath), encoding: .utf8), "wide intro")
    }

    func testLoadRefreshesStaleSnapshotOfTheActiveRatio() throws {
        var project = Project(
            title: "Stale snapshot",
            products: [],
            scenes: [Scene(kind: .hook, text: "latest", duration: 2)]
        )
        project.aspect = .portrait
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(
                scenes: [Scene(kind: .hook, text: "older", duration: 2)],
                intro: nil,
                outro: nil,
                bgm: nil
            )
        ]
        let package = root.appendingPathComponent("Stale snapshot.gadgetcut", isDirectory: true)
        try manager.createDirectory(at: package, withIntermediateDirectories: true)
        // Write project.json directly: save() refreshes the active snapshot,
        // so it cannot reproduce a package left behind by an older build.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(project).write(to: package.appendingPathComponent("project.json"))

        let loaded = try store.load(from: package)

        XCTAssertEqual(loaded.scenes.first?.text, "latest")
        XCTAssertEqual(
            loaded.aspectContents?[Aspect.portrait.rawValue]?.scenes.first?.text,
            "latest",
            "the snapshot of the active ratio must follow the live edit"
        )
    }

    func testReplacingIntroWithSameExtensionUsesNewFile() throws {
        let first = try write("intro-a.mp4", "first intro")
        let second = try write("intro-b.mp4", "second intro")
        let package = root.appendingPathComponent("Replace intro.gadgetcut", isDirectory: true)

        var project = Project(title: "Replace intro", products: [], scenes: [])
        project.intro = MediaAsset(localPath: first.path, kind: .video)
        try store.save(project, to: package)
        let firstPath = try XCTUnwrap(try store.load(from: package).intro?.localPath)

        project.intro = MediaAsset(localPath: second.path, kind: .video)
        try store.save(project, to: package)
        let secondPath = try XCTUnwrap(try store.load(from: package).intro?.localPath)

        XCTAssertNotEqual(firstPath, secondPath, "a same-extension replacement must not reuse the old file")
        XCTAssertEqual(try String(contentsOfFile: secondPath, encoding: .utf8), "second intro")
    }

    func testChangedSourceIsRepackaged() throws {
        let source = try write("hero.jpg", "old bytes")
        let asset = MediaAsset(localPath: source.path, kind: .image)
        let project = Project(
            title: "Refresh",
            products: [Product(source: TestFixtures.payload, media: [asset])],
            scenes: []
        )
        let package = root.appendingPathComponent("Refresh.gadgetcut", isDirectory: true)
        try store.save(project, to: package)

        try Data("new bytes".utf8).write(to: source)
        try manager.setAttributes(
            [.modificationDate: Date().addingTimeInterval(5)],
            ofItemAtPath: source.path
        )
        try store.save(project, to: package)

        let packaged = try XCTUnwrap(try store.load(from: package).products.first?.media.first?.localPath)
        XCTAssertEqual(try String(contentsOfFile: packaged, encoding: .utf8), "new bytes")
    }

    func testUpdateTitleKeepsMediaRelative() throws {
        let source = try write("hero.jpg", "hero")
        let project = Project(
            title: "Before",
            products: [Product(source: TestFixtures.payload, media: [MediaAsset(localPath: source.path, kind: .image)])],
            scenes: []
        )
        let package = root.appendingPathComponent("Before.gadgetcut", isDirectory: true)
        try store.save(project, to: package)

        try store.updateTitle("After", in: package)

        let loaded = try store.load(from: package)
        XCTAssertEqual(loaded.title, "After")
        XCTAssertNotNil(loaded.products.first?.media.first?.localPath)
        let json = try String(contentsOf: package.appendingPathComponent("project.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("\"media/"))
        XCTAssertFalse(json.contains(root.path))
    }

    // MARK: Source JSON

    /// The raw import is what makes "restart from source" possible. It lives
    /// beside `project.json`, not inside it, and a later save without the raw
    /// data must not delete the copy already in the package.
    func testSaveKeepsSourcePickJSONBesideProject() throws {
        let package = root.appendingPathComponent("Source.gadgetcut", isDirectory: true)
        let raw = Data(#"{"v":2,"title":"Source"}"#.utf8)

        try store.save(Project(title: "Source", products: [], scenes: []), to: package, sourcePick: raw)
        XCTAssertEqual(store.sourcePickData(in: package), raw)

        try store.save(try store.load(from: package), to: package)
        XCTAssertEqual(store.sourcePickData(in: package), raw, "saving again must keep the stored source")

        let json = try String(contentsOf: package.appendingPathComponent("project.json"), encoding: .utf8)
        XCTAssertFalse(json.contains(#""v":2"#), "the raw JSON must not be embedded in project.json")
    }

    func testSourcePickIsAbsentForProjectsSavedWithoutIt() throws {
        let package = root.appendingPathComponent("Legacy.gadgetcut", isDirectory: true)
        try store.save(Project(title: "Legacy", products: [], scenes: []), to: package)
        XCTAssertNil(store.sourcePickData(in: package))
    }

    // MARK: Autosave recovery

    func testLoadPrefersNewerAutosaveSnapshot() throws {
        let package = root.appendingPathComponent("Autosaved.gadgetcut", isDirectory: true)
        try store.save(Project(title: "Saved", products: [], scenes: []), to: package)

        var snapshot = try store.load(from: package)
        snapshot.title = "Autosaved"
        snapshot.updatedAt = Date().addingTimeInterval(60)
        let autosave = AutosaveStore(directory: package)
        autosave.setTarget(package.appendingPathComponent("autosave.json"))
        autosave.save(snapshot)

        XCTAssertEqual(try store.load(from: package).title, "Autosaved")
    }

    func testLoadKeepsProjectJSONWhenAutosaveIsOlder() throws {
        let package = root.appendingPathComponent("OlderAutosave.gadgetcut", isDirectory: true)
        try store.save(Project(title: "Saved", products: [], scenes: []), to: package)

        var snapshot = try store.load(from: package)
        snapshot.title = "Stale"
        snapshot.updatedAt = Date().addingTimeInterval(-60)
        let autosave = AutosaveStore(directory: package)
        autosave.setTarget(package.appendingPathComponent("autosave.json"))
        autosave.save(snapshot)

        XCTAssertEqual(try store.load(from: package).title, "Saved")
    }

    /// Renaming from the library must not throw away edits that were autosaved
    /// after the last explicit save. The snapshot stays newer than project.json,
    /// so the new name has to be written into it as well.
    func testUpdateTitleKeepsNewerAutosaveEdits() throws {
        let package = root.appendingPathComponent("Rename.gadgetcut", isDirectory: true)
        try store.save(Project(title: "Old name", products: [], scenes: []), to: package)

        var edited = try store.load(from: package)
        edited.scenes = [Scene(kind: .hook, text: "autosaved edit", duration: 2)]
        edited.updatedAt = Date().addingTimeInterval(1)
        let autosave = AutosaveStore(directory: package)
        autosave.setTarget(package.appendingPathComponent("autosave.json"))
        autosave.save(edited)

        try store.updateTitle("New name", in: package)

        let snapshot = try XCTUnwrap(autosave.load())
        XCTAssertEqual(snapshot.title, "New name")
        XCTAssertEqual(snapshot.scenes.count, 1)

        let loaded = try store.load(from: package)
        XCTAssertEqual(loaded.title, "New name")
        XCTAssertEqual(loaded.scenes.map(\.text), ["autosaved edit"])
    }

    // MARK: Derived caption migration

    /// Older builds stored the narration in `subtitle` too, so a project
    /// opened after the caption split looked unchanged. Loading must re-derive
    /// those captions locally without regenerating the script.
    func testLoadRedrawsCaptionsSavedByAnOlderBuild() throws {
        let narration = "QCY MeloBuds Pro ANC 블루투스 이어폰 46dB 하이브리드 ANC"
        let project = Project(
            title: "Legacy captions",
            products: [],
            scenes: [
                Scene(kind: .hook, text: narration, subtitle: narration, duration: 2),
                Scene(kind: .feature, text: "34시간 재생과 빠른 충전을 지원합니다.", subtitle: nil, duration: 3),
                Scene(kind: .cta, text: "아래 링크에서 확인하세요.", subtitle: "내가 고친 자막", duration: 2)
            ]
        )
        let package = root.appendingPathComponent("Legacy captions.gadgetcut", isDirectory: true)
        try store.save(project, to: package)

        let loaded = try store.load(from: package)

        XCTAssertEqual(loaded.scenes.count, 3)
        XCTAssertNotEqual(loaded.scenes[0].subtitle, loaded.scenes[0].text)
        XCTAssertFalse(loaded.scenes[0].subtitle?.isEmpty ?? true)
        XCTAssertNotEqual(loaded.scenes[1].subtitle, loaded.scenes[1].text)
        XCTAssertEqual(loaded.scenes[2].subtitle, "내가 고친 자막", "a hand-edited caption must be kept")
    }

    func testLoadRedrawsCaptionsInAspectSnapshots() throws {
        let narration = "80ms 저지연 게이밍 모드를 지원합니다."
        var project = Project(
            title: "Snapshot captions",
            products: [],
            scenes: [Scene(kind: .hook, text: "wide", duration: 2)]
        )
        project.aspect = .landscape
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(
                scenes: [Scene(kind: .hook, text: narration, subtitle: narration, duration: 2)]
            )
        ]
        let package = root.appendingPathComponent("Snapshot captions.gadgetcut", isDirectory: true)
        try store.save(project, to: package)

        let loaded = try store.load(from: package)
        let portrait = try XCTUnwrap(loaded.aspectContents?[Aspect.portrait.rawValue])
        XCTAssertEqual(portrait.scenes.count, 1)
        XCTAssertNotEqual(portrait.scenes[0].subtitle, portrait.scenes[0].text)
    }

    // MARK: Helpers

    private func write(_ name: String, _ contents: String) throws -> URL {
        let directory = root.appendingPathComponent("source", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func mediaFileNames(in package: URL) throws -> [String] {
        let media = package.appendingPathComponent("media", isDirectory: true)
        return try manager.contentsOfDirectory(atPath: media.path).filter { !$0.hasPrefix(".") }
    }
}
