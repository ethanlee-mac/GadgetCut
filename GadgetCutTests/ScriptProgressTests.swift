import XCTest
@testable import GadgetCut

// MARK: - Script progress contract

/// The generating screen shows real pipeline stages and a time estimate. These
/// tests pin the contract that matters: the bar never lies before the draft
/// arrives, roundups report per-product progress, and the ETA store falls back
/// to a labelled guess on the first run.
final class ScriptProgressTests: XCTestCase {
    private func makeProgress(
        productCount: Int = 1,
        productIndex: Int = 0,
        expectedSeconds: Double = 20
    ) -> ScriptProgress {
        ScriptProgress(
            productName: "Test Buds",
            productIndex: productIndex,
            productCount: productCount,
            summaryBeats: ["46dB ANC", "30h playtime"],
            modelName: "test-model",
            expectedSeconds: expectedSeconds,
            hasMeasuredTiming: false,
            usedAI: true,
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
    }

    func testStagesAdvanceInOrder() {
        var progress = makeProgress()
        XCTAssertEqual(progress.stage, .preparing)

        progress.beginRequest(attempt: 1)
        XCTAssertEqual(progress.stage, .requesting(attempt: 1))

        progress.beginReview()
        XCTAssertEqual(progress.stage, .reviewing)

        progress.beginRepair(issues: 3)
        XCTAssertEqual(progress.stage, .repairing(issues: 3))

        progress.beginBuilding()
        XCTAssertEqual(progress.stage, .building)

        progress.finish(sceneCount: 9)
        XCTAssertEqual(progress.stage, .finished(sceneCount: 9))
        XCTAssertTrue(progress.isFinished)
    }

    func testRepairIsOnlyMarkedWhenItActuallyRan() {
        var progress = makeProgress()
        progress.beginReview()
        XCTAssertFalse(progress.didRepair)
        progress.beginRepair(issues: 2)
        XCTAssertTrue(progress.didRepair)

        progress.nextProduct(name: "Next", index: 1, beats: [])
        XCTAssertFalse(progress.didRepair, "a new product starts with a clean repair flag")
    }

    func testFractionNeverReachesOneBeforeFinish() {
        var progress = makeProgress(expectedSeconds: 10)
        let start = progress.startedAt
        XCTAssertLessThan(progress.fraction(at: start), 0.12)

        progress.beginRequest(attempt: 1)
        XCTAssertEqual(progress.fraction(at: start), 0.12, accuracy: 0.0001)

        progress.beginBuilding()
        XCTAssertEqual(progress.fraction(at: start), 0.88, accuracy: 0.0001)

        // A much slower run must still cap below 100 %.
        let veryLate = start.addingTimeInterval(600)
        XCTAssertLessThanOrEqual(progress.fraction(at: veryLate), 0.95)

        progress.finish(sceneCount: 9)
        XCTAssertEqual(progress.fraction(at: veryLate), 1, accuracy: 0.0001)
    }

    func testFractionGrowsWithTimeWhileWaiting() {
        var progress = makeProgress(expectedSeconds: 40)
        progress.beginRequest(attempt: 1)
        let start = progress.startedAt
        let early = progress.fraction(at: start.addingTimeInterval(2))
        let late = progress.fraction(at: start.addingTimeInterval(20))
        XCTAssertGreaterThan(late, early)
    }

    func testRemainingSecondsNeverGoesNegative() {
        let progress = makeProgress(expectedSeconds: 20)
        let late = progress.startedAt.addingTimeInterval(500)
        XCTAssertEqual(progress.remainingSeconds(at: late), 2)
        XCTAssertEqual(progress.remainingSeconds(at: progress.startedAt), 20)
    }

    func testRoundupReportsOverallProductProgress() {
        var progress = makeProgress(productCount: 3, productIndex: 0)
        let start = progress.startedAt
        progress.beginRequest(attempt: 1)
        // First of three products: the bar only covers a third.
        XCTAssertLessThan(progress.fraction(at: start), 0.1)
        XCTAssertTrue(progress.isRoundup)
        XCTAssertEqual(progress.productLabel, "1/3 · Test Buds")

        progress.nextProduct(name: "Second", index: 1, beats: ["one fact"])
        XCTAssertEqual(progress.productLabel, "2/3 · Second")
        XCTAssertEqual(progress.summaryBeats, ["one fact"])
        XCTAssertEqual(progress.stage, .preparing)
        // Moving on means the elapsed clock restarts for the next product.
        XCTAssertGreaterThan(progress.startedAt, start)

        progress.finish(sceneCount: 9)
        XCTAssertGreaterThan(progress.fraction(at: start), 0.6)
        XCTAssertLessThan(progress.fraction(at: start), 1)
    }

    func testSingleProductLabelIsJustTheName() {
        let progress = makeProgress()
        XCTAssertFalse(progress.isRoundup)
        XCTAssertEqual(progress.productLabel, "Test Buds")
    }

    func testDurationText() {
        XCTAssertEqual(ScriptProgress.durationText(0), "0:00")
        XCTAssertEqual(ScriptProgress.durationText(25), "0:25")
        XCTAssertEqual(ScriptProgress.durationText(125), "2:05")
    }

    func testTimingStoreUsesFallbackThenRecordsMeasurement() {
        let suiteName = "ScriptTimingStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fallback = ScriptTimingStore.expectedSeconds(for: " Model-A ", defaults: defaults)
        XCTAssertFalse(fallback.measured)
        XCTAssertEqual(fallback.seconds, ScriptTimingStore.fallbackSeconds)

        ScriptTimingStore.record(seconds: 42, for: "model-a", defaults: defaults)
        let measured = ScriptTimingStore.expectedSeconds(for: "MODEL-A", defaults: defaults)
        XCTAssertTrue(measured.measured)
        XCTAssertEqual(measured.seconds, 42)
    }

    func testTimingStoreClampsSillyValues() {
        let suiteName = "ScriptTimingStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        ScriptTimingStore.record(seconds: 0.1, for: "m", defaults: defaults)
        XCTAssertEqual(ScriptTimingStore.expectedSeconds(for: "m", defaults: defaults).seconds, 3)

        ScriptTimingStore.record(seconds: 5_000, for: "m", defaults: defaults)
        XCTAssertEqual(ScriptTimingStore.expectedSeconds(for: "m", defaults: defaults).seconds, 240)
    }

    func testExpectedSecondsHasAFloorForInstantModels() {
        let progress = makeProgress(expectedSeconds: 0)
        XCTAssertEqual(progress.expectedSeconds, 3)
    }
}
