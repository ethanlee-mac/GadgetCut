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

    func testOneLongClipNeverReplaysTheSameSeconds() {
        let product = makeProduct(videoDurations: [45])
        let scenes = makeScenes(count: 4)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.count, 4)
        XCTAssertEqual(assignments.map(\.mediaStart), [0, 8, 16, 24])
        for left in 0..<assignments.count {
            for right in (left + 1)..<assignments.count {
                let a = assignments[left]
                let b = assignments[right]
                XCTAssertFalse(
                    a.mediaStart < b.mediaStart + b.takeLength
                        && b.mediaStart < a.mediaStart + a.takeLength,
                    "takes overlap: \(a) / \(b)"
                )
            }
        }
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

    func testExplicitVideoIsKeptAndItsFootageIsConsumed() {
        let product = makeProduct(videoDurations: [30, 20])
        let explicit = product.media[2].id
        var first = makeScenes(count: 1)[0]
        first.mediaID = explicit
        let second = makeScenes(count: 1)[0]
        let input = [first, second]

        let assignments = BrollPlanner.assignments(scenes: input, product: product)

        XCTAssertEqual(assignments.count, 1)
        XCTAssertEqual(assignments[0].sceneID, second.id)
        XCTAssertEqual(assignments[0].mediaID, product.media[3].id)
        XCTAssertEqual(assignments[0].mediaStart, 0, accuracy: 0.0001)
    }

    func testTwoVideosAlternateAndAdvance() {
        let product = makeProduct(videoDurations: [30, 20])
        let scenes = makeScenes(count: 3)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.map(\.mediaID), [
            product.media[2].id,
            product.media[3].id,
            product.media[2].id
        ])
        XCTAssertEqual(assignments.map(\.mediaStart), [0, 0, 8])
    }

    func testApplyIsIdempotentAndReportsRealChanges() {
        let product = makeProduct(videoDurations: [45])
        var scenes = makeScenes(count: 3)

        let first = BrollPlanner.apply(to: &scenes, product: product)
        let second = BrollPlanner.apply(to: &scenes, product: product)

        XCTAssertEqual(first, 3)
        XCTAssertEqual(second, 0)
        XCTAssertTrue(scenes.allSatisfy { $0.mediaID == product.media[2].id })
        XCTAssertEqual(scenes.map(\.mediaStartValue), [0, 8, 16])
        XCTAssertTrue(scenes.allSatisfy { $0.motion == .none }, "video takes are hard cuts")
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

    func testShortClipIsNotReplayedAcrossScenes() {
        // 5s of footage cannot cover two 8s scenes. Replaying it from 0 was the
        // "same clip three times" bug; the second scene must stay on its still.
        let product = makeProduct(videoDurations: [5])
        let scenes = makeScenes(count: 2, duration: 8)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.count, 1)
        XCTAssertEqual(assignments[0].mediaStart, 0, accuracy: 0.0001)
    }

    func testClipIsDroppedOnceCoverageFallsBelowTheFloor() {
        // 4s scenes need 3.2s of footage. After two takes on a 9s clip only 1s
        // is left, which would freeze for most of a scene.
        let product = makeProduct(videoDurations: [9])
        let scenes = makeScenes(count: 3, duration: 4)

        let assignments = BrollPlanner.assignments(scenes: scenes, product: product)

        XCTAssertEqual(assignments.map(\.mediaStart), [0, 4])
    }

    func testOverlappingLegacyTakesAreRepaired() {
        let product = makeProduct(videoDurations: [45])
        let video = product.media[2].id
        var scenes = makeScenes(count: 2, duration: 4, mediaID: video)
        scenes[0].mediaStart = 0
        scenes[1].mediaStart = 0

        let changed = BrollPlanner.apply(to: &scenes, product: product)

        XCTAssertEqual(changed, 1)
        XCTAssertEqual(scenes[0].mediaStart, 0)
        XCTAssertEqual(scenes[1].mediaStart, 4)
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

    // MARK: Roundup

    private func makeRoundupProduct(title: String, videoDuration: Double) -> Product {
        var product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: title,
            images: ["https://example.com/\(title).jpg"],
            features: ["Feature"],
            description: "Description"
        ))
        var asset = MediaAsset(remoteURL: "https://example.com/\(title).mp4", kind: .video)
        asset.status = .ready
        asset.duration = videoDuration
        product.media.append(asset)
        return product
    }

    func testRoundupFillsEachProductWithItsOwnVideo() {
        let first = makeRoundupProduct(title: "Alpha", videoDuration: 40)
        let second = makeRoundupProduct(title: "Beta", videoDuration: 25)
        let firstVideo = first.media.first { $0.kind == .video }!.id
        let secondVideo = second.media.first { $0.kind == .video }!.id
        var scenes = [
            Scene(productID: first.id, kind: .hook, text: "1위, Alpha", mediaID: first.media[0].id, duration: 5),
            Scene(productID: first.id, kind: .feature, text: "Alpha feature", mediaID: first.media[0].id, duration: 6),
            Scene(productID: second.id, kind: .hook, text: "2위, Beta", mediaID: second.media[0].id, duration: 5),
            Scene(productID: second.id, kind: .feature, text: "Beta feature", mediaID: second.media[0].id, duration: 6)
        ]

        let changed = BrollPlanner.apply(to: &scenes, products: [first, second])

        XCTAssertEqual(changed, 2)
        XCTAssertEqual(scenes[1].mediaID, firstVideo)
        XCTAssertEqual(scenes[3].mediaID, secondVideo)
        XCTAssertEqual(scenes[0].mediaID, first.media[0].id, "hooks stay on stills")
        XCTAssertEqual(scenes[2].mediaID, second.media[0].id, "hooks stay on stills")
    }

    func testRoundupTreatsScenesWithoutProductIDAsFirstProduct() {
        let first = makeRoundupProduct(title: "Alpha", videoDuration: 40)
        let second = makeRoundupProduct(title: "Beta", videoDuration: 25)
        let firstVideo = first.media.first { $0.kind == .video }!.id
        var scenes = [
            Scene(kind: .feature, text: "Legacy scene", mediaID: nil, duration: 6),
            Scene(productID: second.id, kind: .feature, text: "Beta feature", mediaID: nil, duration: 6)
        ]

        let changed = BrollPlanner.apply(to: &scenes, products: [first, second])

        XCTAssertEqual(changed, 2)
        XCTAssertEqual(scenes[0].mediaID, firstVideo)
        XCTAssertEqual(scenes[1].mediaID, second.media.first { $0.kind == .video }!.id)
    }

    func testRoundupSkipsProductWithoutVideo() {
        let withVideo = makeRoundupProduct(title: "Alpha", videoDuration: 40)
        var second = makeRoundupProduct(title: "Beta", videoDuration: 0)
        second.media.removeAll { $0.kind == .video }
        var scenes = [
            Scene(productID: withVideo.id, kind: .feature, text: "Alpha", mediaID: nil, duration: 6),
            Scene(productID: second.id, kind: .feature, text: "Beta", mediaID: nil, duration: 6)
        ]

        _ = BrollPlanner.apply(to: &scenes, products: [withVideo, second])

        XCTAssertEqual(scenes[0].mediaID, withVideo.media.first { $0.kind == .video }!.id)
        XCTAssertNil(scenes[1].mediaID, "a product without video must not borrow another product's clip")
    }
}
