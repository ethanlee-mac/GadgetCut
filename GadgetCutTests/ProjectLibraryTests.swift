import XCTest
@testable import GadgetCut

final class ProjectLibraryTests: XCTestCase {
    private var root: URL!
    private let manager = FileManager.default
    private var library: ProjectLibrary!

    override func setUpWithError() throws {
        root = manager.temporaryDirectory
            .appendingPathComponent("GadgetCutLibrary-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        library = ProjectLibrary(root: root)
    }

    override func tearDownWithError() throws {
        try? manager.removeItem(at: root)
    }

    func testRenameChangesFolderAndProjectTitle() throws {
        let package = try makePackage(title: "Old title")
        let entry = library.entry(for: package)

        let renamed = try library.rename(entry, to: "New title")

        XCTAssertEqual(renamed.lastPathComponent, "New title.gadgetcut")
        XCTAssertFalse(manager.fileExists(atPath: package.path))
        XCTAssertEqual(try ProjectStore().load(from: renamed).title, "New title")
        XCTAssertEqual(library.entry(for: renamed).title, "New title")
    }

    func testRenameSameFolderStillUpdatesStaleTitle() throws {
        let package = try makePackage(title: "Stale title")
        let entry = ProjectLibrary.Entry(
            url: package,
            title: "Stale title",
            updatedAt: Date(),
            sceneCount: 0,
            duration: 0,
            isReadable: true
        )

        let renamed = try library.rename(entry, to: "Stale title")

        XCTAssertEqual(renamed, package)
        XCTAssertEqual(try ProjectStore().load(from: package).title, "Stale title")
    }

    func testRenameSanitizesFolderName() throws {
        let package = try makePackage(title: "Clean")
        let entry = library.entry(for: package)

        let renamed = try library.rename(entry, to: "  A/B: C?  ")

        XCTAssertEqual(renamed.lastPathComponent, "A-B- C-.gadgetcut")
        XCTAssertEqual(try ProjectStore().load(from: renamed).title, "A-B- C-")
    }

    func testRenameWithDifferentCaseChangesFolder() throws {
        let package = try makePackage(title: "case name")
        let renamed = try library.rename(library.entry(for: package), to: "Case Name")

        XCTAssertEqual(renamed.lastPathComponent, "Case Name.gadgetcut")
        XCTAssertTrue(manager.fileExists(atPath: renamed.path))
        XCTAssertEqual(try ProjectStore().load(from: renamed).title, "Case Name")
    }

    func testRenameToExistingTitleUsesSuffixedFolder() throws {
        _ = try makePackage(title: "Taken")
        let package = try makePackage(title: "Source")

        let renamed = try library.rename(library.entry(for: package), to: "Taken")

        XCTAssertEqual(renamed.lastPathComponent, "Taken 2.gadgetcut")
        XCTAssertEqual(try ProjectStore().load(from: renamed).title, "Taken 2")
    }

    func testEntriesSortNewestFirst() throws {
        let older = try makePackage(title: "Older")
        let newer = try makePackage(title: "Newer")
        try manager.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-3600)],
            ofItemAtPath: older.path
        )
        var project = try ProjectStore().load(from: newer)
        project.touch()
        try ProjectStore().save(project, to: newer)

        let titles = library.entries().map(\.title)
        XCTAssertEqual(titles, ["Newer", "Older"])
    }

    // MARK: Helpers

    private func makePackage(title: String) throws -> URL {
        let url = root.appendingPathComponent("\(title).gadgetcut", isDirectory: true)
        try ProjectStore().save(Project(title: title, products: [], scenes: []), to: url)
        return url
    }
}
