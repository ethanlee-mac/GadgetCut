import XCTest
@testable import GadgetCut

@MainActor
final class ExportCoordinatorTests: XCTestCase {
    private var directory: URL!
    private var coordinator: ExportCoordinator!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        coordinator = ExportCoordinator()
        coordinator.autoStart = false
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Helpers

    private func makePackage(_ title: String, aspect: Aspect = .landscape) throws -> URL {
        let url = directory.appendingPathComponent("\(title).gadgetcut", isDirectory: true)
        var project = Project(title: title, products: [], scenes: [])
        project.aspect = aspect
        try ProjectStore().save(project, to: url)
        return url
    }

    private var sampleResult: ExportService.Result {
        ExportService.Result(
            urls: [URL(fileURLWithPath: "/tmp/out.mp4")],
            sidecars: [],
            sceneDurations: [:],
            usedFallbackVoice: false,
            totalDuration: 12
        )
    }

    // MARK: Tests

    func testEnqueueReadsTitleAndIgnoresDuplicates() throws {
        let package = try makePackage("충전 스테이션")
        coordinator.enqueue(
            packages: [package],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )
        coordinator.enqueue(
            packages: [package],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        XCTAssertEqual(coordinator.jobs.count, 1)
        XCTAssertEqual(coordinator.jobs.first?.title, "충전 스테이션")
        XCTAssertFalse(coordinator.isRunning)
    }

    /// "Current ratio" in the export window means each package's own saved
    /// ratio, not both ratios for every package.
    func testCurrentChoiceUsesEachPackageRatio() throws {
        let wide = try makePackage("가로 프로젝트", aspect: .landscape)
        let tall = try makePackage("세로 프로젝트", aspect: .portrait)

        coordinator.enqueue(
            packages: [wide, tall],
            aspects: nil,
            settings: AppSettings(),
            language: .ko
        )

        XCTAssertEqual(coordinator.jobs.count, 2)
        XCTAssertEqual(coordinator.jobs.first { $0.title == "가로 프로젝트" }?.aspects, [.landscape])
        XCTAssertEqual(coordinator.jobs.first { $0.title == "세로 프로젝트" }?.aspects, [.portrait])
    }

    func testFailedProjectDoesNotStopTheQueue() async throws {
        let broken = directory.appendingPathComponent("broken.gadgetcut", isDirectory: true)
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        let good = try makePackage("정상 프로젝트")

        coordinator.enqueue(
            packages: [broken, good],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        let result = sampleResult
        coordinator.exportAction = { project, _, _, _, progress in
            progress(0.5, "export.stage.frames")
            if project.title == "정상 프로젝트" {
                return result
            }
            throw AppError(.render, 9, messageKey: "error.render.export", detail: "broken package")
        }

        let finished = expectation(description: "queue finished")
        coordinator.onFinished = { finished.fulfill() }
        coordinator.start()
        await fulfillment(of: [finished], timeout: 20)

        XCTAssertFalse(coordinator.isRunning)
        XCTAssertEqual(coordinator.jobs.count, 2)
        XCTAssertEqual(coordinator.failedCount, 1)
        XCTAssertEqual(coordinator.doneCount, 1)
        XCTAssertEqual(coordinator.jobs.last?.outputs.count, 1)
    }

    func testRetryOnlyRunsFailedJobs() async throws {
        let good = try makePackage("정상 프로젝트")
        let bad = try makePackage("깨진 프로젝트")
        coordinator.enqueue(
            packages: [bad, good],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        var attempted: [String] = []
        let result = sampleResult
        coordinator.exportAction = { project, _, _, _, _ in
            attempted.append(project.title)
            if project.title == "정상 프로젝트" {
                return result
            }
            throw AppError(.render, 9, messageKey: "error.render.export", detail: "always fails")
        }

        let first = expectation(description: "first run")
        coordinator.onFinished = { first.fulfill() }
        coordinator.start()
        await fulfillment(of: [first], timeout: 20)
        XCTAssertEqual(attempted.count, 2)
        XCTAssertEqual(coordinator.failedCount, 1)

        attempted.removeAll()
        let second = expectation(description: "retry run")
        coordinator.onFinished = { second.fulfill() }
        coordinator.retryFailed()
        await fulfillment(of: [second], timeout: 20)
        XCTAssertEqual(attempted, ["깨진 프로젝트"], "only the failed job is retried")
    }

    func testCancelMarksJobCancelled() throws {
        let package = try makePackage("취소할 프로젝트")
        let job = coordinator.enqueue(
            project: Project(title: "취소할 프로젝트", products: [], scenes: []),
            projectURL: package,
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )
        coordinator.cancel(job.id)
        XCTAssertTrue(coordinator.jobs.contains { $0.id == job.id })
    }

    func testClearFinishedRemovesDoneJobs() throws {
        let package = try makePackage("끝난 프로젝트")
        coordinator.enqueue(
            packages: [package],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )
        guard let id = coordinator.jobs.first?.id else { return XCTFail("no job") }
        coordinator.remove(id)
        XCTAssertTrue(coordinator.jobs.isEmpty)
    }

    func testIsExportingTracksQueuedProject() throws {
        let project = Project(title: "대기 프로젝트", products: [], scenes: [])
        coordinator.enqueue(
            project: project,
            projectURL: nil,
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )
        XCTAssertTrue(coordinator.isExporting(projectID: project.id))
        XCTAssertNotNil(coordinator.job(forProject: project.id))
    }

    func testEnqueueSameProjectTwiceKeepsOneSlot() throws {
        let project = Project(title: "중복 프로젝트", products: [], scenes: [])
        let first = coordinator.enqueue(
            project: project,
            projectURL: nil,
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )
        let second = coordinator.enqueue(
            project: project,
            projectURL: nil,
            aspects: [.portrait],
            settings: AppSettings(),
            language: .ko
        )

        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(coordinator.jobs.count, 1)
    }

    func testRemoveRunningJobCancelsItAndContinuesQueue() async throws {
        let first = try makePackage("첫 번째")
        let second = try makePackage("두 번째")
        coordinator.enqueue(
            packages: [first, second],
            aspects: [.landscape],
            settings: AppSettings(),
            language: .ko
        )

        let started = expectation(description: "first job started")
        let finished = expectation(description: "queue finished")
        let result = sampleResult
        coordinator.exportAction = { project, _, _, _, _ in
            if project.title == "첫 번째" {
                started.fulfill()
                try await Task.sleep(nanoseconds: 30_000_000_000)
            }
            return result
        }
        coordinator.onFinished = { finished.fulfill() }
        coordinator.start()
        await fulfillment(of: [started], timeout: 10)

        let runningID = try XCTUnwrap(coordinator.runningJobID)
        coordinator.remove(runningID)
        XCTAssertFalse(coordinator.jobs.contains { $0.id == runningID })

        await fulfillment(of: [finished], timeout: 10)
        XCTAssertEqual(coordinator.jobs.map(\.title), ["두 번째"])
        XCTAssertEqual(coordinator.jobs.first?.state, .done)
    }
}
