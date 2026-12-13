import XCTest
@testable import GadgetCut

/// Ratio-specific film content. A project starts with one shared script; a
/// ratio only gets its own snapshot after it is edited, and `resolved(for:)`
/// is what preview/export use to read the right version.
final class AspectContentTests: XCTestCase {
    private func scene(_ text: String, kind: SceneKind = .feature, role: SceneRole? = nil) -> Scene {
        Scene(kind: kind, text: text, role: role, duration: 2)
    }

    func testResolvedUsesSnapshotOnlyForItsRatio() {
        var project = Project(title: "Split", products: [], scenes: [scene("wide")])
        project.aspect = .landscape
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(scenes: [scene("tall")], intro: nil, outro: nil, bgm: nil)
        ]

        XCTAssertEqual(project.resolved(for: .landscape).scenes.first?.text, "wide")
        XCTAssertEqual(project.resolved(for: .portrait).scenes.first?.text, "tall")
        XCTAssertEqual(project.resolved(for: .portrait).aspect, .portrait)
        XCTAssertTrue(project.hasDedicatedContent(for: .portrait))
        XCTAssertFalse(project.hasDedicatedContent(for: .landscape))
    }

    func testResolvedFallsBackToLiveContentWhenRatioHasNoSnapshot() {
        var project = Project(title: "Shared", products: [], scenes: [scene("script")])
        project.aspect = .landscape

        let portrait = project.resolved(for: .portrait)

        XCTAssertEqual(portrait.scenes.first?.text, "script")
        XCTAssertEqual(portrait.aspect, .portrait)
        XCTAssertFalse(project.hasDedicatedContent(for: .portrait))
    }

    func testApplyingVariantUpdatesHookAndCTAInRatioSnapshots() {
        let hook = scene("Hook one", kind: .hook, role: .hook)
        let cta = scene("CTA one", kind: .cta, role: .cta)
        var project = Project(title: "Variants", products: [], scenes: [hook, cta])
        project.variants = VariantSet(hooks: ["Hook one", "Hook two"], ctas: ["CTA one", "CTA two"])
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(scenes: [hook, cta], intro: nil, outro: nil, bgm: nil)
        ]

        let copy = project.applyingVariant(hookIndex: 1, ctaIndex: 1)

        XCTAssertEqual(copy.scenes.first?.text, "Hook two")
        XCTAssertEqual(copy.scenes.last?.text, "CTA two")
        XCTAssertEqual(copy.aspectContents?[Aspect.portrait.rawValue]?.scenes.first?.text, "Hook two")
        XCTAssertEqual(copy.aspectContents?[Aspect.portrait.rawValue]?.scenes.last?.text, "CTA two")
        XCTAssertEqual(project.aspectContents?[Aspect.portrait.rawValue]?.scenes.first?.text, "Hook one", "the original must not mutate")
    }

    // MARK: - Apply live edits to the other ratio

    func testApplyLiveContentOverwritesOtherRatioSnapshot() {
        var project = Project(title: "Copy", products: [], scenes: [scene("wide edit")])
        project.aspect = .landscape
        project.aspectContents = [
            Aspect.portrait.rawValue: AspectContent(scenes: [scene("old tall")], intro: nil, outro: nil, bgm: nil)
        ]

        project.applyLiveContent(to: .portrait)

        let portrait = project.resolved(for: .portrait)
        XCTAssertEqual(portrait.scenes.map(\.text), ["wide edit"])
        XCTAssertEqual(project.resolved(for: .landscape).scenes.map(\.text), ["wide edit"],
                       "the active ratio must keep its own film")
        XCTAssertTrue(project.hasDedicatedContent(for: .portrait))
    }

    func testApplyLiveContentCarriesSceneMediaAndTiming() {
        let mediaID = UUID()
        var edited = scene("wide edit")
        edited.mediaID = mediaID
        edited.mediaStart = 3.5
        edited.imageScale = 1.4
        var project = Project(title: "Media", products: [], scenes: [edited])
        project.aspect = .portrait
        project.aspectContents = [
            Aspect.landscape.rawValue: AspectContent(scenes: [scene("old wide")], intro: nil, outro: nil, bgm: nil)
        ]

        project.applyLiveContent(to: .landscape)

        let landscape = project.resolved(for: .landscape).scenes.first
        XCTAssertEqual(landscape?.text, "wide edit")
        XCTAssertEqual(landscape?.mediaID, mediaID)
        XCTAssertEqual(landscape?.mediaStart, 3.5)
        XCTAssertEqual(landscape?.imageScale, 1.4)
        XCTAssertEqual(landscape?.duration, 2)
    }

    func testApplyLiveContentIgnoresTheActiveRatio() {
        var project = Project(title: "Same", products: [], scenes: [scene("wide")])
        project.aspect = .landscape

        project.applyLiveContent(to: .landscape)

        XCTAssertNil(project.aspectContents, "copying a ratio onto itself must be a no-op")
    }

    func testApplyLiveContentCreatesSnapshotWhenOtherRatioWasShared() {
        var project = Project(title: "Shared", products: [], scenes: [scene("script")])
        project.aspect = .landscape
        XCTAssertFalse(project.hasDedicatedContent(for: .portrait))

        project.applyLiveContent(to: .portrait)

        XCTAssertTrue(project.hasDedicatedContent(for: .portrait))
        XCTAssertEqual(project.resolved(for: .portrait).scenes.first?.text, "script")
    }
}
