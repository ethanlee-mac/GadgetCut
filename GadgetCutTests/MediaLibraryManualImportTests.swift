import XCTest
@testable import GadgetCut

/// Hand-added media on the 수집 screen: dropped files are copied into the cache
/// and judged by UTType, and a repeated drop reuses the same bytes.
@MainActor
final class MediaLibraryManualImportTests: XCTestCase {
    private var root: URL!
    private var library: MediaLibrary!

    /// 1×1 transparent PNG, enough for `MediaProbe` to read a real bitmap.
    private let pngData = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
    )!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaLibraryManualImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        library = MediaLibrary(cacheRoot: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testSupportedFileRecognizesImagesAndMovies() {
        XCTAssertTrue(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.png")))
        XCTAssertTrue(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.heic")))
        XCTAssertTrue(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.mov")))
        XCTAssertTrue(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.mp4")))
        XCTAssertFalse(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.txt")))
        XCTAssertFalse(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a.pdf")))
        XCTAssertFalse(MediaLibrary.isSupportedFile(URL(fileURLWithPath: "/tmp/a")))
    }

    func testImportFileCopiesIntoCacheAndProbesTheCopy() throws {
        let source = root.appendingPathComponent("listing.png")
        try pngData.write(to: source)

        let asset = try library.importFile(at: source)

        XCTAssertEqual(asset.kind, .image)
        XCTAssertEqual(asset.fileName, "listing.png")
        XCTAssertEqual(asset.status, .ready)
        XCTAssertEqual(asset.pixelWidth, 1)
        XCTAssertEqual(asset.pixelHeight, 1)
        // The project owns a copy, so deleting the source cannot break export.
        let localPath = try XCTUnwrap(asset.localPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: localPath))
        XCTAssertNotEqual(localPath, source.path)
        try FileManager.default.removeItem(at: source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: localPath))
    }

    func testImportImageDataDeduplicatesByContent() throws {
        let first = try library.importImageData(pngData)
        let second = try library.importImageData(pngData)

        XCTAssertEqual(first.fileName, second.fileName)
        XCTAssertEqual(first.localPath, second.localPath)
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(files.count, 1)
    }

    func testImportFileRejectsUnreadableImage() throws {
        let source = root.appendingPathComponent("broken.png")
        try Data("not a picture".utf8).write(to: source)

        let asset = try library.importFile(at: source)

        XCTAssertEqual(asset.status, .failed)
    }
}
