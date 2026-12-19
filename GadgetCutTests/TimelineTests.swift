import XCTest
@testable import GadgetCut

final class TimelineTests: XCTestCase {
    private func scene(_ text: String, duration: Double, kind: SceneKind = .feature) -> Scene {
        Scene(kind: kind, text: text, keyword: nil, mediaID: nil, duration: duration)
    }

    func testTimelineIsDeterministic() {
        let scenes = [scene("a", duration: 2.4), scene("b", duration: 3.1), scene("c", duration: 1.7)]
        let first = TimelineBuilder.build(scenes: scenes)
        let second = TimelineBuilder.build(scenes: scenes)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.totalDuration, 7.2, accuracy: 0.0001)
    }

    func testSnapsToFrameBoundaries() {
        let timeline = TimelineBuilder.build(scenes: [scene("a", duration: 2.0)])
        for timed in timeline.scenes {
            let frame = 1.0 / 30.0
            XCTAssertEqual(timed.start / frame, (timed.start / frame).rounded(), accuracy: 0.0001)
            XCTAssertEqual(timed.end / frame, (timed.end / frame).rounded(), accuracy: 0.0001)
        }
    }

    func testMinimumDuration() {
        let timeline = TimelineBuilder.build(scenes: [scene("tiny", duration: 0.1)])
        XCTAssertGreaterThanOrEqual(timeline.scenes[0].duration, 0.8 - 0.0001)
    }

    func testSceneLookupAtBoundary() {
        let scenes = [scene("a", duration: 2.0), scene("b", duration: 2.0)]
        let timeline = TimelineBuilder.build(scenes: scenes)
        XCTAssertEqual(timeline.scene(at: 0)?.scene.text, "a")
        XCTAssertEqual(timeline.scene(at: 1.99)?.scene.text, "a")
        XCTAssertEqual(timeline.scene(at: 2.0)?.scene.text, "b")
        XCTAssertEqual(timeline.scene(at: 999)?.scene.text, "b")
    }

    func testEmptyTimeline() {
        let timeline = TimelineBuilder.build(scenes: [])
        XCTAssertTrue(timeline.scenes.isEmpty)
        XCTAssertEqual(timeline.totalDuration, 0)
        XCTAssertNil(timeline.scene(at: 1))
    }

    func testTimecodeFormats() {
        XCTAssertEqual(TimelineBuilder.timecode(0), "00.0")
        XCTAssertEqual(TimelineBuilder.timecode(5.25), "05.2")
        XCTAssertEqual(TimelineBuilder.timecode(65.5), "01:05.5")
        XCTAssertEqual(TimelineBuilder.timecode(-3), "00.0")
    }

    func testSceneFactoryAssignsMediaInOrder() {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "Media order",
            images: ["https://example.com/1.jpg", "https://example.com/2.jpg"],
            features: ["a"]
        ))
        let draft = ScriptDraft(
            title: "t",
            hook: "h",
            scenes: [
                ScriptSceneDraft(kind: .hook, text: "one", visual: "hero", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "two", visual: "closeup", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "three", visual: "detail", keyword: nil),
                ScriptSceneDraft(kind: .price, text: "four", visual: "price", keyword: nil),
                ScriptSceneDraft(kind: .cta, text: "five", visual: "cta", keyword: nil)
            ],
            description: nil,
            titleVariants: nil
        )
        let scenes = SceneFactory.scenes(from: draft, product: product)
        XCTAssertEqual(scenes.count, 5)
        XCTAssertEqual(scenes[0].mediaID, product.media[0].id)
        XCTAssertEqual(scenes[1].mediaID, product.media[1].id)
        XCTAssertEqual(scenes[2].mediaID, product.media[0].id)
        XCTAssertEqual(scenes[0].motion, .punchIn)
        XCTAssertEqual(scenes[0].transition, .fade)
        XCTAssertEqual(scenes[1].transition, .cut)
        XCTAssertEqual(scenes[2].transition, .crossDissolve)
        XCTAssertEqual(scenes[3].transition, .crossDissolve)
        XCTAssertEqual(scenes[4].transition, .fade)
        XCTAssertTrue(scenes.allSatisfy { $0.duration >= 2.0 && $0.duration <= 9.0 })
    }

    func testSceneFactoryVariesMotionByRoleAndLength() {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "Motion",
            images: ["https://example.com/1.jpg"],
            features: ["a"]
        ))
        let draft = ScriptDraft(
            title: "t",
            hook: "h",
            scenes: [
                ScriptSceneDraft(kind: .hook, text: "hook", visual: "hero", keyword: nil),
                // Short feature beats get the quick push; long ones drift.
                ScriptSceneDraft(kind: .feature, text: "short", visual: "closeup", keyword: nil),
                ScriptSceneDraft(kind: .feature, text: "a much longer feature line", visual: "detail", keyword: nil),
                ScriptSceneDraft(kind: .price, text: "price", visual: "price", keyword: nil),
                ScriptSceneDraft(kind: .cta, text: "cta", visual: "cta", keyword: nil)
            ],
            description: nil,
            titleVariants: nil
        )
        let scenes = SceneFactory.scenes(from: draft, product: product)
        XCTAssertEqual(scenes[0].motion, .punchIn)
        XCTAssertEqual(scenes[1].motion, .punchIn)
        XCTAssertEqual(scenes[2].motion, .kenBurns)
        XCTAssertEqual(scenes[3].motion, .punchIn)
        XCTAssertEqual(scenes[4].motion, .kenBurns)
    }
}

// MARK: - Subtitle geometry

final class SubtitleTests: XCTestCase {
    func testDefaultPositionsPerAspect() {
        XCTAssertEqual(Aspect.landscape.defaultSubtitlePosition.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(Aspect.landscape.defaultSubtitlePosition.y, 0.84, accuracy: 0.0001)
        XCTAssertEqual(Aspect.portrait.defaultSubtitlePosition.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(Aspect.portrait.defaultSubtitlePosition.y, 0.76, accuracy: 0.0001)
    }

    func testClampBounds() {
        XCTAssertEqual(SubtitlePosition(x: -1, y: 99).clamped().x, 0.08, accuracy: 0.0001)
        XCTAssertEqual(SubtitlePosition(x: -1, y: 99).clamped().y, 0.94, accuracy: 0.0001)
        XCTAssertEqual(SubtitlePosition(x: 0.5, y: 0.5).clamped(), SubtitlePosition(x: 0.5, y: 0.5))
    }

    func testAspectPositionsAreIndependent() {
        var settings = SubtitleSettings()
        settings.setPosition(SubtitlePosition(x: 0.3, y: 0.7), for: .landscape)
        XCTAssertEqual(settings.position(for: .landscape).x, 0.3, accuracy: 0.0001)
        XCTAssertEqual(settings.position(for: .portrait).y, 0.76, accuracy: 0.0001)
    }

    func testDefaultGapIsFourPixels() {
        let style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .landscape)
        XCTAssertEqual(style.outlineGap, 4, accuracy: 0.0001)
        XCTAssertTrue((0...12).contains(style.outlineGap))
    }

    func testPresetKeepsGapInRange() {
        for preset in StylePreset.all {
            for aspect in Aspect.allCases {
                let style = SubtitleStyle.preset(preset.id, aspect: aspect)
                XCTAssertTrue((0...12).contains(style.outlineGap), "\(preset.id) gap out of range")
                XCTAssertGreaterThan(style.fontSize, 0)
            }
        }
    }

    @MainActor
    func testRendererProducesImageAndGapAffectsInkBounds() {
        let base = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .landscape)
        var noGap = base
        noGap.outlineGap = 0
        var wideGap = base
        wideGap.outlineGap = 10

        let first = SubtitleRenderer.shared.render(text: "140W charging", keyword: "140W", style: noGap, aspect: .landscape)
        let second = SubtitleRenderer.shared.render(text: "140W charging", keyword: "140W", style: wideGap, aspect: .landscape)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        guard let first, let second else { return }
        XCTAssertGreaterThan(first.size.width, 0)
        XCTAssertGreaterThan(first.size.height, 0)
        // Padding is outline + gap + 6 on every side, so a 10px gap must grow the canvas.
        XCTAssertGreaterThan(second.size.width, first.size.width)
        XCTAssertGreaterThan(second.size.height, first.size.height)
        XCTAssertEqual(Double(second.size.width - first.size.width), 20, accuracy: 2)
    }

    @MainActor
    func testRendererRejectsEmptyText() {
        XCTAssertNil(SubtitleRenderer.shared.render(text: "   ", keyword: nil, style: SubtitleStyle(), aspect: .landscape))
    }
}

// MARK: - Scene trim

final class SceneTrimTests: XCTestCase {
    func testLegacySceneWithoutMediaStartDecodes() throws {
        let scene = Scene(kind: .feature, text: "Trim me", duration: 3)
        let data = try JSONEncoder().encode(scene)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "mediaStart")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(Scene.self, from: legacy)
        XCTAssertEqual(decoded.mediaStartValue, 0)
        XCTAssertNil(decoded.mediaStart)
        XCTAssertEqual(decoded.imageScaleValue, 1.0, accuracy: 0.001)
        XCTAssertNil(decoded.imageScale)
    }

    func testMediaStartClampsToSourceDuration() {
        var asset = MediaAsset(kind: .video)
        asset.duration = 10
        var scene = Scene(kind: .feature, text: "Trim me", duration: 3)
        scene.mediaStart = 12
        XCTAssertEqual(scene.clampedMediaStart(for: asset), 9.9, accuracy: 0.001)
        XCTAssertEqual(scene.maxMediaStart(for: asset), 9.9, accuracy: 0.001)
        scene.mediaStart = -2
        XCTAssertEqual(scene.clampedMediaStart(for: asset), 0, accuracy: 0.001)
    }

    func testImageScaleDefaultsAndClamps() {
        var scene = Scene(kind: .feature, text: "Scale me", duration: 3)
        XCTAssertEqual(scene.imageScaleValue, 1.0, accuracy: 0.001)
        scene.imageScale = 2
        XCTAssertEqual(scene.imageScaleValue, 1.25, accuracy: 0.001)
        scene.imageScale = 0.2
        XCTAssertEqual(scene.imageScaleValue, 0.60, accuracy: 0.001)
    }

    func testMediaStartWithoutDurationFallsBackToZero() {
        var scene = Scene(kind: .feature, text: "Trim me", duration: 3)
        scene.mediaStart = 4
        XCTAssertEqual(scene.clampedMediaStart(for: nil), 0, accuracy: 0.001)
    }

    // MARK: - Scene media assignment

    func testMediaPicksGiveEverySceneItsOwnImage() {
        let images = (0..<22).map { _ in MediaAsset(kind: .image) }
        let picks = SceneFactory.mediaPicks(images: images, sceneCount: 7)

        XCTAssertEqual(picks.count, 7)
        XCTAssertNil(picks.compactMap { $0 }.first { _ in false })
        XCTAssertEqual(Set(picks.compactMap { $0 }).count, 7, "no image may repeat: \(picks)")
        // Spread over the whole gallery, not just the first seven files.
        XCTAssertEqual(picks.first!, images.first!.id)
        XCTAssertEqual(picks.last!, images.last!.id)
    }

    func testMediaPicksSpreadSmallGalleryWithoutReuse() {
        let images = (0..<9).map { _ in MediaAsset(kind: .image) }
        let picks = SceneFactory.mediaPicks(images: images, sceneCount: 5)
        XCTAssertEqual(Set(picks.compactMap { $0 }).count, 5, "no image may repeat: \(picks)")
        XCTAssertEqual(picks.last!, images.last!.id)
    }

    func testMediaPicksRepeatOnlyWhenGalleryIsTooSmall() {
        let images = (0..<3).map { _ in MediaAsset(kind: .image) }
        let picks = SceneFactory.mediaPicks(images: images, sceneCount: 7)
        XCTAssertEqual(picks.count, 7)
        XCTAssertEqual(Set(picks.compactMap { $0 }).count, 3)
        XCTAssertTrue(picks.allSatisfy { $0 != nil })
    }

    func testMediaPicksHandleEmptyGalleryAndNoScenes() {
        XCTAssertTrue(SceneFactory.mediaPicks(images: [], sceneCount: 0).isEmpty)
        XCTAssertEqual(SceneFactory.mediaPicks(images: [], sceneCount: 3).count, 3)
        XCTAssertTrue(SceneFactory.mediaPicks(images: [], sceneCount: 3).allSatisfy { $0 == nil })
    }
}
