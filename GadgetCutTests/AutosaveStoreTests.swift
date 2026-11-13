import XCTest
@testable import GadgetCut

final class AutosaveStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutAutosave-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSaveLoadRoundTrip() throws {
        let store = AutosaveStore(directory: directory)
        let project = makeProject()
        store.save(project)

        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.title, project.title)
        XCTAssertEqual(loaded.scenes.count, project.scenes.count)
        XCTAssertEqual(loaded.scenes.first?.text, project.scenes.first?.text)
        XCTAssertEqual(loaded.products.count, 1)
    }

    func testMissingFileReturnsNil() {
        XCTAssertNil(AutosaveStore(directory: directory).load())
    }

    func testCorruptFileReturnsNil() throws {
        let store = AutosaveStore(directory: directory)
        try Data("not json".utf8).write(to: directory.appendingPathComponent("project.json"))
        XCTAssertNil(store.load())
    }

    func testClearRemovesSnapshot() throws {
        let store = AutosaveStore(directory: directory)
        store.save(makeProject())
        XCTAssertNotNil(store.load())
        store.clear()
        XCTAssertNil(store.load())
    }

    private func makeProject() -> Project {
        var scene = Scene(kind: .hook, text: "자동 저장 테스트", duration: 2.5)
        scene.keyword = "자동 저장"
        return Project(
            title: "Autosave",
            products: [Product(source: SampleLibrary.payload, media: [])],
            scenes: [scene]
        )
    }
}
