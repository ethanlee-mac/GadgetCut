import AppKit
import XCTest
@testable import GadgetCut

/// v0.7.0: the persistent bottom chapter rail is drawn by `FrameComposer`, so
/// preview and export share the same scene number, keyword chip, and segmented
/// progress on normal and layout scenes, without letting bottom-anchored
/// content (captions, hero, layout cards) collide with it.
final class ChapterRailTests: XCTestCase {
    private let sceneCount = 5

    // MARK: Rail presence

    func testRailRendersOnNormalAndLayoutScenesInBothAspects() throws {
        let project = try makeProject()
        for aspect in Aspect.allCases {
            for index in project.scenes.indices {
                let scene = project.scenes[index]
                let early = try render(
                    project,
                    aspect: aspect,
                    scene: scene,
                    at: scene.duration * 0.2,
                    counterIndex: index,
                    counterCount: sceneCount
                )
                let late = try render(
                    project,
                    aspect: aspect,
                    scene: scene,
                    at: scene.duration * 0.8,
                    counterIndex: index,
                    counterCount: sceneCount
                )
                let rail = railRange(aspect: aspect)
                let label = "\(scene.layout?.rawValue ?? scene.kind.rawValue)-\(aspect.rawValue)"

                let inRail = try changedPixels(early, late, rows: rail)
                XCTAssertGreaterThan(
                    inRail,
                    0,
                    "\(label): current segment must grow with scene progress"
                )
                let aboveRail = try changedPixels(early, late, rows: 0..<rail.lowerBound)
                XCTAssertEqual(
                    aboveRail,
                    0,
                    "\(label): scene content above the rail must stay still with progress"
                )

                let accent = try accentPixels(early, rows: rail)
                XCTAssertGreaterThan(accent, 0, "\(label): rail should show the accent tick/segments")
            }
        }
    }

    func testRailFollowsSceneIndexAndCount() throws {
        var project = try makeProject()
        // The top-right HUD counter also follows counterIndex; this test is
        // about the rail, so hide the HUD and leave the rail number alone.
        var overlay = OverlaySettings.minimalDefault
        overlay.showsCounter = false
        project.overlay = overlay
        let scene = project.scenes[0]
        for aspect in Aspect.allCases {
            let first = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 0,
                counterCount: sceneCount
            )
            let third = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 3,
                counterCount: sceneCount
            )
            let rail = railRange(aspect: aspect)
            let inRail = try changedPixels(first, third, rows: rail)
            XCTAssertGreaterThan(
                inRail,
                0,
                "\(aspect.rawValue): rail number and segment states must follow the scene index"
            )
            let aboveRail = try changedPixels(first, third, rows: 0..<rail.lowerBound)
            XCTAssertEqual(aboveRail, 0, "\(aspect.rawValue): only the rail may depend on scene index")
        }
    }

    // MARK: Rail parts

    func testSegmentedProgressFillsCompletedAndCurrentSegments() throws {
        var project = try makeProject()
        project.scenes[0].keyword = nil
        let scene = project.scenes[0]
        for aspect in Aspect.allCases {
            let rail = railRange(aspect: aspect)
            let start = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.01,
                counterIndex: 2,
                counterCount: sceneCount
            )
            let middle = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 2,
                counterCount: sceneCount
            )
            let end = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.99,
                counterIndex: 2,
                counterCount: sceneCount
            )

            let startFill = try accentPixels(start, rows: rail)
            let middleFill = try accentPixels(middle, rows: rail)
            let endFill = try accentPixels(end, rows: rail)
            let firstHalf = middleFill - startFill
            let secondHalf = endFill - middleFill
            XCTAssertGreaterThan(firstHalf, 20, "\(aspect.rawValue): current segment should fill")
            XCTAssertGreaterThan(secondHalf, 20, "\(aspect.rawValue): current segment should keep filling")
            XCTAssertLessThan(
                Double(max(firstHalf, secondHalf)) / Double(min(firstHalf, secondHalf)),
                1.6,
                "\(aspect.rawValue): half-progress increments should add similar fill"
            )
        }
    }

    func testKeywordChipDrawsInsideRail() throws {
        var withKeyword = try makeProject()
        withKeyword.scenes[0].keyword = "140W 초고속"
        let withoutKeyword = try makeKeywordlessProject()
        let scene = withKeyword.scenes[0]

        for aspect in Aspect.allCases {
            let rail = railRange(aspect: aspect)
            let full = try render(
                withKeyword,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount
            )
            let bare = try render(
                withoutKeyword,
                aspect: aspect,
                scene: withoutKeyword.scenes[0],
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount
            )
            let inRail = try changedPixels(full, bare, rows: rail)
            XCTAssertGreaterThan(inRail, 50, "\(aspect.rawValue): keyword chip should change rail pixels")

            let fullAccent = try accentPixels(full, rows: rail)
            let bareAccent = try accentPixels(bare, rows: rail)
            XCTAssertGreaterThan(
                fullAccent - bareAccent,
                20,
                "\(aspect.rawValue): keyword chip uses the accent fill"
            )
            let aboveRail = try changedPixels(full, bare, rows: 0..<rail.lowerBound)
            XCTAssertEqual(aboveRail, 0, "\(aspect.rawValue): the keyword chip belongs to the rail only")
        }
    }

    func testPreviewAndExportShareRailGeometry() throws {
        let project = try makeProject()
        let scene = project.scenes[0]
        for aspect in Aspect.allCases {
            let preview = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount,
                size: aspect.previewSize
            )
            let export = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount,
                size: aspect.pixelSize
            )
            let previewAccent = try accentPixels(preview, rows: railRange(aspect: aspect, size: aspect.previewSize))
            let exportAccent = try accentPixels(export, rows: railRange(aspect: aspect, size: aspect.pixelSize))
            XCTAssertGreaterThan(previewAccent, 0)
            XCTAssertGreaterThan(exportAccent, 0)
            let areaScale = (aspect.pixelSize.width / aspect.previewSize.width)
                * (aspect.pixelSize.height / aspect.previewSize.height)
            let ratio = Double(exportAccent) / Double(previewAccent)
            XCTAssertEqual(
                ratio,
                Double(areaScale),
                accuracy: Double(areaScale) * 0.25,
                "\(aspect.rawValue): export rail must scale with preview rail"
            )
        }
    }

    // MARK: Clamping / exclusions

    func testLowSubtitleStaysAboveRail() throws {
        var project = try makeProject()
        let scene = project.scenes[0]
        for aspect in Aspect.allCases {
            project.subtitle.setPosition(SubtitlePosition(x: 0.5, y: 0.99), for: aspect)
            let rail = railRange(aspect: aspect)
            let withCaption = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount,
                drawsSubtitles: true
            )
            let withoutCaption = try render(
                project,
                aspect: aspect,
                scene: scene,
                at: scene.duration * 0.5,
                counterIndex: 1,
                counterCount: sceneCount,
                drawsSubtitles: false
            )
            let bledIntoRail = try changedPixels(withCaption, withoutCaption, rows: rail)
            XCTAssertLessThan(
                bledIntoRail,
                150,
                "\(aspect.rawValue): a caption dragged to the bottom must clamp above the rail"
            )
            let aboveRail = try changedPixels(withCaption, withoutCaption, rows: 0..<rail.lowerBound)
            XCTAssertGreaterThan(
                aboveRail,
                500,
                "\(aspect.rawValue): the clamped caption should still render above the rail"
            )
        }
    }

    func testRailIsAbsentOnIntroAndOutroCards() throws {
        let project = try makeProject()
        for kind in [SceneKind.intro, .outro] {
            var scene = Scene(kind: kind, text: project.title, duration: 2)
            scene.transition = .cut
            let timeline = TimelineBuilder.build(scenes: [scene])
            func frame(counterIndex: Int) throws -> CGImage {
                let composer = FrameComposer(
                    project: project,
                    aspect: .landscape,
                    timeline: timeline,
                    size: Aspect.landscape.previewSize,
                    useVideoFrames: false,
                    language: .ko,
                    channelName: "GADGETCUT",
                    drawsSubtitles: false,
                    counterIndex: counterIndex,
                    counterCount: 4
                )
                return try XCTUnwrap(composer.render(at: 1.0))
            }
            let first = try frame(counterIndex: 0)
            let second = try frame(counterIndex: 3)
            let changed = try changedPixels(first, second, rows: 0..<first.height)
            XCTAssertEqual(changed, 0, "\(kind.rawValue): cards keep the thin card progress bar, not the rail")
        }
    }

    // MARK: Fixtures

    private func makeProject() throws -> Project {
        let heroURL = try XCTUnwrap(
            TestFixtures.mediaURL("product-hero", extension: "jpg"),
            "test fixture media missing"
        )
        var hero = MediaAsset(localPath: heroURL.path, kind: .image)
        hero.status = .ready
        hero.pixelWidth = 1200
        hero.pixelHeight = 1200
        hero.fileName = "product-hero.jpg"

        var product = Product(source: TestFixtures.payload, media: [hero])
        product.source.features = [
            "140W total output with PD 3.1",
            "7 USB-C + 1 USB-A, 8-in-1",
            "Real-time power display",
            "Foldable travel plug"
        ]
        let layouts: [SceneLayout?] = [nil, .specCard, .comparison, .statHighlight, .topHook]
        let texts = [
            "이게 46달러라고? 140와트 충전 스테이션이에요.",
            "한 번에 여덟 대를 충전하는 140W 데스크 충전기.",
            "포트마다 PD 3.1을 지원해요. 노트북도 직결됩니다.",
            "140W 고속 충전, 30분이면 노트북이 80%까지 차요.",
            "이 가격에 140W 8포트라고?"
        ]
        let scenes = layouts.enumerated().map { index, layout -> Scene in
            var scene = Scene(
                productID: product.id,
                kind: .feature,
                text: texts[index],
                keyword: index == 0 ? "140W 초고속" : nil,
                mediaID: hero.id,
                duration: 3
            )
            scene.layout = layout
            scene.motion = .none
            scene.transition = .cut
            return scene
        }
        return Project(title: "ASOMETECH 140W 충전 스테이션", products: [product], scenes: scenes)
    }

    private func makeKeywordlessProject() throws -> Project {
        var project = try makeProject()
        project.scenes[0].keyword = nil
        return project
    }

    // MARK: Rendering / pixels

    private func render(
        _ project: Project,
        aspect: Aspect,
        scene: Scene,
        at time: Double,
        counterIndex: Int,
        counterCount: Int,
        drawsSubtitles: Bool = false,
        size: CGSize? = nil
    ) throws -> CGImage {
        let timeline = TimelineBuilder.build(scenes: [scene])
        let composer = FrameComposer(
            project: project,
            aspect: aspect,
            timeline: timeline,
            size: size ?? aspect.previewSize,
            useVideoFrames: false,
            language: .ko,
            channelName: "GADGETCUT",
            drawsSubtitles: drawsSubtitles,
            counterIndex: counterIndex,
            counterCount: counterCount
        )
        return try XCTUnwrap(composer.render(at: time))
    }

    /// Rows occupied by the rail (top-down bitmap indices) at the given size.
    private func railRange(aspect: Aspect, size: CGSize? = nil) -> Range<Int> {
        let canvas = size ?? aspect.previewSize
        let scale = canvas.width / aspect.pixelSize.width
        let railHeight = (aspect == .portrait ? 88 : 52) * scale
        let height = Int(canvas.height.rounded())
        let top = Int((canvas.height - railHeight).rounded())
        return top..<height
    }

    private func changedPixels(
        _ lhs: CGImage,
        _ rhs: CGImage,
        rows: Range<Int>
    ) throws -> Int {
        let a = try pixels(lhs)
        let b = try pixels(rhs)
        XCTAssertEqual(lhs.width, rhs.width)
        XCTAssertEqual(lhs.height, rhs.height)
        let width = lhs.width
        var changed = 0
        for y in rows {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let dr = abs(Int(a[index]) - Int(b[index]))
                let dg = abs(Int(a[index + 1]) - Int(b[index + 1]))
                let db = abs(Int(a[index + 2]) - Int(b[index + 2]))
                if max(dr, max(dg, db)) > 8 { changed += 1 }
            }
        }
        return changed
    }

    /// Counts pixels tinted with the composed accent color (`#6D5EF8`) in the
    /// given rows. The scrim + rail background keeps the underlying photo dark,
    /// so only accent graphics (tick, chip, progress fill) match.
    private func accentPixels(_ image: CGImage, rows: Range<Int>) throws -> Int {
        let data = try pixels(image)
        let width = image.width
        var count = 0
        for y in rows {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let r = Int(data[index])
                let g = Int(data[index + 1])
                let b = Int(data[index + 2])
                if b > 140, r < 200, b - max(r, g) > 60 {
                    count += 1
                }
            }
        }
        return count
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        let width = image.width
        let height = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw XCTSkip("could not create bitmap context") }
        return data
    }
}
