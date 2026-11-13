import XCTest
@testable import GadgetCut

final class BrollPlannerTests: XCTestCase {
    // MARK: Fixtures

    private func makeProduct(videoDurations: [Double]) -> Product {
        var product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "B-roll product",
            images: ["https://example.com/1.jpg", "https://example.com/2.jpg"],
            features: ["140W output"]
        ))
        for duration in videoDurations {
            var asset = MediaAsset(remoteURL: "https://example.com/clip.mp4", kind: .video)
            asset.status = .ready
            asset.duration = duration
            product.media.append(asset)
        }
        return product
    }

    private func makeScenes(
        count: Int,
        duration: Double = 8,
        kinds: [SceneKind]? = nil,
        mediaID: UUID? = nil
    ) -> [Scene] {
        (0..<count).map { index in
            Scene(
                kind: kinds?[index] ?? .feature,
                text: "Scene \(index)",
                mediaID: mediaID,
                duration: duration
            )
        }
    }

    // MARK: Tests

    func testOneVideoFillsThreeFeatureScenesWithSpreadOffsets() {
        let product = makeProduct(videoDurations: [45])
        let scenes = makeScenes(count: 4)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.count, 3)
        XCTAssertEqual(assignments.map(\.mediaID), Array(repeating: product.media[2].id, count: 3))
        XCTAssertEqual(assignments[0].mediaStart, 0, accuracy: 0.0001)
        XCTAssertEqual(assignments[1].mediaStart, 12.92, accuracy: 0.0001)
        XCTAssertEqual(assignments[2].mediaStart, 23.99, accuracy: 0.0001)
    }

    func testNoReadyVideoLeavesScenesUntouched() {
        var product = makeProduct(videoDurations: [])
        var pending = MediaAsset(remoteURL: "https://example.com/pending.mp4", kind: .video)
        pending.duration = 45
        pending.status = .pending
        product.media.append(pending)

        var scenes = makeScenes(count: 3)
        let before = scenes
        let changed = BrollPlanner.apply(to: &scenes, product: product)

        XCTAssertEqual(changed, 0)
        XCTAssertTrue(BrollPlanner.assignments(scenes: scenes, product: product).isEmpty)
        XCTAssertEqual(scenes, before)
    }

    func testExplicitVideoOnASceneIsKept() {
        let product = makeProduct(videoDurations: [30, 20])
        let explicit = product.media[3].id
        let scenes = makeScenes(count: 2, mediaID: nil)
        var first = scenes[0]
        first.mediaID = explicit
        let input = [first, scenes[1]]

        let assignments = BrollPlanner.assignments(scenes: input, product: product)

        XCTAssertEqual(assignments.count, 2)
        XCTAssertEqual(assignments[0].mediaID, explicit)
        XCTAssertEqual(assignments[0].mediaStart, 0, accuracy: 0.0001)
    }

    func testTwoVideosAlternateAcrossSlots() {
        let product = makeProduct(videoDurations: [30, 20])
        let scenes = makeScenes(count: 3)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.map(\.mediaID), [
            product.media[2].id,
            product.media[3].id,
            product.media[2].id
        ])
    }

    func testApplyIsIdempotentAndReportsRealChanges() {
        let product = makeProduct(videoDurations: [45])
        var scenes = makeScenes(count: 3)

        let first = BrollPlanner.apply(to: &scenes, product: product)
        let second = BrollPlanner.apply(to: &scenes, product: product)

        XCTAssertEqual(first, 3)
        XCTAssertEqual(second, 0)
        XCTAssertTrue(scenes.allSatisfy { $0.mediaID == product.media[2].id })
    }

    func testMaxScenesLimitAndNonFeatureKindsAreSkipped() {
        let product = makeProduct(videoDurations: [45])
        let scenes = makeScenes(
            count: 4,
            kinds: [.hook, .feature, .price, .feature]
        )

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product, maxScenes: 1)

        XCTAssertEqual(assignments.count, 1)
        XCTAssertEqual(assignments[0].sceneID, scenes[1].id)
    }

    func testShortVideoStartsAtZero() {
        let product = makeProduct(videoDurations: [5])
        let scenes = makeScenes(count: 2, duration: 8)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.map(\.mediaStart), [0, 0])
    }

    func testSceneFactoryAutomaticallyUsesVideoForFeatureScenes() {
        let product = makeProduct(videoDurations: [45])
        let draft = ScriptDraft(
            title: "B-roll",
            hook: "hook",
            scenes: [
                ScriptSceneDraft(kind: .hook, text: "Hook line", visual: "hero", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "Feature one", visual: "closeup", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "Feature two", visual: "detail", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "Feature three", visual: "detail", keyword: nil),
                ScriptSceneDraft(kind: .price, text: "Price line", visual: "price", keyword: nil)
            ],
            description: nil,
            titleVariants: nil
        )

        let scenes = SceneFactory.scenes(from: draft, product: product)
        let videoID = product.media[2].id
        let features = scenes.filter { $0.kind == .feature }

        XCTAssertEqual(features.count, 3)
        XCTAssertTrue(features.allSatisfy { $0.mediaID == videoID })
        let starts = features.map(\.mediaStartValue)
        XCTAssertEqual(starts[0], 0, accuracy: 0.0001)
        XCTAssertGreaterThan(starts[1], 0)
        XCTAssertGreaterThan(starts[2], starts[1])
        for (scene, start) in zip(features, starts) {
            XCTAssertLessThanOrEqual(start + scene.duration, 45)
        }
        XCTAssertNotEqual(scenes.first { $0.kind == .hook }?.mediaID, videoID)
        XCTAssertNotEqual(scenes.first { $0.kind == .price }?.mediaID, videoID)
    }
}