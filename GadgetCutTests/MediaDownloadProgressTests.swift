import XCTest
@testable import GadgetCut

/// The import screen promises real download counters: how many images and
/// videos are still coming, how far the current file is, how fast and how
/// long. These tests pin the arithmetic so the panel cannot drift into
/// decorative numbers again.
final class MediaDownloadProgressTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    func testFractionIncludesCurrentFileBytes() {
        var stats = MediaDownloadStats(plannedImages: 3, plannedVideos: 1, startedAt: start)
        stats.finishFile(kind: .image, bytes: 100)
        stats.beginFile(name: "b.jpg")
        stats.currentFraction = 0.5
        // One full item plus half of the second, over four planned items.
        XCTAssertEqual(stats.fraction, 0.375, accuracy: 0.0001)
    }

    func testFractionCapsAtOne() {
        var stats = MediaDownloadStats(plannedImages: 1, plannedVideos: 0, startedAt: start)
        stats.finishedImages = 1
        stats.currentFraction = 0.9
        XCTAssertEqual(stats.fraction, 1)
    }

    func testEtaUsesMeasuredPerItemTime() {
        var stats = MediaDownloadStats(plannedImages: 4, plannedVideos: 2, startedAt: start)
        stats.finishedImages = 2
        let eta = stats.etaSeconds(at: start.addingTimeInterval(10))
        // 10s for 2 items = 5s each, 4 still to go.
        XCTAssertEqual(eta ?? -1, 20, accuracy: 0.0001)
    }

    func testEtaIsNilWhenNothingFinishedOrNothingLeft() {
        var fresh = MediaDownloadStats(plannedImages: 2, plannedVideos: 0, startedAt: start)
        XCTAssertNil(fresh.etaSeconds(at: start.addingTimeInterval(5)))
        fresh.finishedImages = 2
        XCTAssertNil(fresh.etaSeconds(at: start.addingTimeInterval(5)))
    }

    func testFinishAndFailKeepPerKindCounts() {
        var stats = MediaDownloadStats(plannedImages: 2, plannedVideos: 1, startedAt: start)
        stats.beginFile(name: "a.jpg")
        stats.noteProgress(received: 400, expected: 1_000, now: start.addingTimeInterval(1))
        stats.finishFile(kind: .image, bytes: 1_000)
        XCTAssertEqual(stats.finishedImages, 1)
        XCTAssertEqual(stats.transferredBytes, 1_000)
        XCTAssertEqual(stats.currentName, "")
        XCTAssertEqual(stats.currentFraction, 0)

        stats.beginFile(name: "clip.mp4")
        stats.failFile(kind: .video)
        XCTAssertEqual(stats.failed, 1)
        XCTAssertEqual(stats.finishedVideos, 0)
        XCTAssertEqual(stats.remaining, 1)
        XCTAssertTrue(stats.isActive)
    }

    func testSpeedIsSmoothedOverSamples() {
        var stats = MediaDownloadStats(plannedImages: 1, plannedVideos: 0, startedAt: start)
        stats.beginFile(name: "a.jpg")
        // First sample only sets the baseline.
        stats.noteProgress(received: 500, expected: 2_000, now: start)
        XCTAssertEqual(stats.bytesPerSecond, 0)
        // 500 more bytes in 0.5s = 1000 B/s, and the first value is adopted.
        stats.noteProgress(received: 1_000, expected: 2_000, now: start.addingTimeInterval(0.5))
        XCTAssertEqual(stats.bytesPerSecond, 1_000, accuracy: 0.5)
        // 500 more in 0.5s again: smoothed, never zero.
        stats.noteProgress(received: 1_500, expected: 2_000, now: start.addingTimeInterval(1))
        XCTAssertEqual(stats.bytesPerSecond, 1_000, accuracy: 0.5)
    }

    func testStatsStartFinishedFromPlan() {
        var stats = MediaDownloadStats(plannedImages: 4, plannedVideos: 1, reused: 7, startedAt: start)
        XCTAssertEqual(stats.total, 5)
        XCTAssertEqual(stats.finished, 0)
        stats.finishedImages = 4
        stats.finishedVideos = 1
        XCTAssertFalse(stats.isActive)
        XCTAssertEqual(stats.fraction, 1)
    }

    @MainActor
    func testPlanCountsOnlyAssetsThatStillNeedTheNetwork() throws {
        let library = MediaLibrary()
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("gadgetcut-plan-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF]).write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }

        let onDisk = MediaAsset(remoteURL: "https://example.com/local.jpg", localPath: temp.path, kind: .image)
        let cachedImage = MediaAsset(remoteURL: "https://example.com/cached.jpg", kind: .image)
        let missingVideo = MediaAsset(remoteURL: "https://example.com/\(UUID().uuidString).mp4", kind: .video)
        let plan = library.downloadPlan(for: [onDisk, cachedImage, missingVideo])

        XCTAssertFalse(library.needsDownload(onDisk))
        XCTAssertTrue(library.needsDownload(missingVideo))
        let cachedNeedsDownload = library.needsDownload(cachedImage)
        XCTAssertEqual(plan.images, cachedNeedsDownload ? 1 : 0)
        XCTAssertEqual(plan.videos, 1)
        XCTAssertEqual(plan.total, plan.images + 1)
        // The local file is always reused; the cached URL only when its hash
        // file already exists on this machine.
        XCTAssertEqual(plan.reused, cachedNeedsDownload ? 1 : 2)
    }

    @MainActor
    func testBatchIgnoresStaleToken() {
        let library = MediaLibrary()
        let first = library.beginBatch(plan: MediaDownloadPlan(images: 1, videos: 0), startedAt: start)
        let second = library.beginBatch(plan: MediaDownloadPlan(images: 2, videos: 1), startedAt: start)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertEqual(library.downloadStats?.total, 3)
        if let first { library.endBatch(first) }
        XCTAssertEqual(library.downloadStats?.total, 3, "an older batch must not clear the newer one")
        if let second { library.endBatch(second) }
        XCTAssertNil(library.downloadStats)
    }

    @MainActor
    func testEmptyPlanPublishesNoStats() {
        let library = MediaLibrary()
        XCTAssertNil(library.beginBatch(plan: MediaDownloadPlan(), startedAt: start))
        XCTAssertNil(library.downloadStats)
    }
}
