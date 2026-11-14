import XCTest
@testable import GadgetCut

/// The batch queue must keep going when one project fails, and it must not
/// queue the same package twice.
@MainActor
final class BatchExportQueueTests: XCTestCase {
    private var directory: URL!
    private var queue: BatchExportQueue!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutBatch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        queue = BatchExportQueue()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePackage(_ title: String) throws -> URL {
        let folder = directory.appendingPathComponent("\(title).gadgetcut", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let project = Project(
            title: title,
            products: [],
            scenes: [Scene(kind: .hook, text: "테스트 문장", duration: 2.0)]
        )
        // The store reads packages with ISO-8601 dates, so the fixture has to
        // use the same encoder.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        try data.write(to: folder.appendingPathComponent("project.json"))
        return folder
    }

    func testAddReadsTitleAndIgnoresDuplicates() throws {
        let package = try makePackage("충전 스테이션")
        queue.add(projects: [package])
        queue.add(projects: [package])

        XCTAssertEqual(queue.items.count, 1)
        XCTAssertEqual(queue.items.first?.title, "충전 스테이션")
        XCTAssertEqual(queue.items.first?.state, .queued)
    }

    func testFailedProjectDoesNotStopTheQueue() async throws {
        let broken = directory.appendingPathComponent("broken.gadgetcut", isDirectory: true)
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        let good = try makePackage("정상 프로젝트")

        queue.add(projects: [broken, good])

        let exported = ExportService.Result(
            urls: [URL(fileURLWithPath: "/tmp/out.mp4")],
            sidecars: [],
            sceneDurations: [:],
            usedFallbackVoice: false,
            totalDuration: 12
        )
        queue.exportAction = { project, _, _, _, progress in
            progress(0.5, "export.stage.frames")
            if project.title == "정상 프로젝트" {
                return exported
            }
            throw AppError(.render, 9, messageKey: "error.render.export", detail: "broken package")
        }

        let finished = expectation(description: "batch finished")
        queue.onFinished = { finished.fulfill() }
        queue.run(settings: AppSettings(), language: .ko, aspects: [.landscape])
        await fulfillment(of: [finished], timeout: 20)

        XCTAssertFalse(queue.isRunning)
        XCTAssertEqual(queue.items.count, 2)
        XCTAssertEqual(queue.items[0].state, .failed)
        XCTAssertEqual(queue.items[1].state, .done)
        XCTAssertEqual(queue.doneCount, 1)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertEqual(queue.items[1].outputs.count, 1)
        XCTAssertFalse(queue.items[0].message.isEmpty)
    }

    func testRetryOnlyRunsFailedItems() async throws {
        let broken = try makePackage("깨진 프로젝트")
        let good = try makePackage("정상 프로젝트")
        queue.add(projects: [broken, good])

        var attempted: [String] = []
        queue.exportAction = { project, _, _, _, _ in
            attempted.append(project.title)
            if project.title == "정상 프로젝트" {
                return ExportService.Result(
                    urls: [URL(fileURLWithPath: "/tmp/out.mp4")],
                    sidecars: [],
                    sceneDurations: [:],
                    usedFallbackVoice: false,
                    totalDuration: 5
                )
            }
            throw AppError(.render, 9, messageKey: "error.render.export", detail: "always fails")
        }

        let first = expectation(description: "first run")
        queue.onFinished = { first.fulfill() }
        queue.run(settings: AppSettings(), language: .ko, aspects: [.landscape])
        await fulfillment(of: [first], timeout: 20)
        XCTAssertEqual(attempted.count, 2)
        XCTAssertEqual(queue.failedCount, 1)
        XCTAssertEqual(queue.doneCount, 1)

        attempted.removeAll()
        let second = expectation(description: "retry run")
        queue.onFinished = { second.fulfill() }
        queue.run(settings: AppSettings(), language: .ko, aspects: [.landscape], retryFailedOnly: true)
        await fulfillment(of: [second], timeout: 20)
        XCTAssertEqual(attempted, ["깨진 프로젝트"], "only the failed project is retried")
    }

    func testRetrySkipsFinishedItems() async throws {
        let good = try makePackage("정상 프로젝트")
        queue.add(projects: [good])
        guard let id = queue.items.first?.id else { return XCTFail("no item") }
        queue.update(id) { $0.state = .done }

        var attempted: [String] = []
        queue.exportAction = { project, _, _, _, _ in
            attempted.append(project.title)
            throw AppError(.render, 9, messageKey: "error.render.export", detail: "never runs")
        }

        let finished = expectation(description: "retry run")
        queue.onFinished = { finished.fulfill() }
        queue.run(settings: AppSettings(), language: .ko, aspects: [.landscape], retryFailedOnly: true)
        await fulfillment(of: [finished], timeout: 20)
        XCTAssertTrue(attempted.isEmpty, "a finished project is not retried")
    }

    func testClearFinishedRemovesDoneItems() throws {
        let package = try makePackage("끝난 프로젝트")
        queue.add(projects: [package])
        guard let id = queue.items.first?.id else { return XCTFail("no item") }
        queue.update(id) { $0.state = .done }

        queue.clearFinished()

        XCTAssertTrue(queue.items.isEmpty)
    }
}
