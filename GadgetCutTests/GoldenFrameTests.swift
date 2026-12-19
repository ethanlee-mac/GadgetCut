import AppKit
import XCTest
@testable import GadgetCut

/// Pixel snapshots for the four product-scene kinds in both aspect ratios.
///
/// Frames are rendered at 540p (the preview size) to keep the committed PNGs
/// small while still exercising the shared `FrameComposer` layout. Missing
/// goldens are written next to this file and fail once; review, commit, rerun.
/// Delete a golden to regenerate it after an intentional visual change.
final class GoldenFrameTests: XCTestCase {
    private let cases: [(kind: SceneKind, text: String, keyword: String)] = [
        (.hook, "이게 46달러라고? 140와트 충전 스테이션이에요.", "46달러"),
        (.feature, "USB-C 케이블 네 개가 자동으로 감겨요.", "자동으로"),
        (.price, "지금 46달러, 이 가격이면 바로 사야죠.", "46달러"),
        (.cta, "링크는 설명란에 있어요. 지금 확인하세요.", "설명란")
    ]

    func testProductSceneGoldenFrames() throws {
        let project = try makeProject()
        let goldenDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Golden", isDirectory: true)
        try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
        let updateGoldens = FileManager.default.fileExists(
            atPath: goldenDirectory.appendingPathComponent(".update-goldens").path
        )

        for aspect in Aspect.allCases {
            for (index, item) in cases.enumerated() {
                let scene = project.scenes[index]
                let timeline = TimelineBuilder.build(scenes: [scene])
                let composer = FrameComposer(
                    project: project,
                    aspect: aspect,
                    timeline: timeline,
                    size: aspect.previewSize,
                    useVideoFrames: false,
                    language: .ko,
                    channelName: "GADGETCUT",
                    drawsSubtitles: true,
                    counterIndex: index,
                    counterCount: cases.count
                )
                let image = try XCTUnwrap(
                    composer.render(at: scene.duration * 0.4),
                    "render failed for \(item.kind.rawValue)-\(aspect.rawValue)"
                )
                let name = "\(item.kind.rawValue)-\(aspect.rawValue)"
                let url = goldenDirectory.appendingPathComponent("\(name).png")

                guard !updateGoldens, FileManager.default.fileExists(atPath: url.path) else {
                    try writePNG(image, to: url)
                    if !updateGoldens {
                        XCTFail("Created missing golden \(name).png — review it, commit it, then rerun.")
                    }
                    continue
                }

                let golden = try loadPNG(url)
                let diff = try compare(image, golden)
                XCTAssertLessThan(diff.meanAbsoluteError, 1.0, "\(name): mean channel error too high")
                XCTAssertLessThan(diff.changedFraction, 0.005, "\(name): too many changed pixels")
            }
        }
    }

    func testCardGoldenFrames() throws {
        let project = try makeCardProject()
        let goldenDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Golden", isDirectory: true)
        try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
        let updateGoldens = FileManager.default.fileExists(
            atPath: goldenDirectory.appendingPathComponent(".update-goldens").path
        )

        for aspect in Aspect.allCases {
            var intro = Scene(kind: .intro, text: project.title, duration: 2.0)
            intro.transition = .cut
            var outro = Scene(
                kind: .outro,
                text: L10n.string("export.outro.cta", language: .ko),
                duration: 2.5
            )
            outro.transition = .cut
            let timeline = TimelineBuilder.build(scenes: [intro, outro])
            let composer = FrameComposer(
                project: project,
                aspect: aspect,
                timeline: timeline,
                size: aspect.previewSize,
                useVideoFrames: false,
                language: .ko,
                channelName: "GIFT TO ME",
                drawsSubtitles: false
            )

            let frames = [
                ("intro", 0.6),
                ("outro", 2.0 + 1.0)
            ]
            for (name, time) in frames {
                let image = try XCTUnwrap(composer.render(at: time), "card render failed for \(name)-\(aspect.rawValue)")
                let goldenName = "card-\(name)-\(aspect.rawValue)"
                let url = goldenDirectory.appendingPathComponent("\(goldenName).png")

                guard !updateGoldens, FileManager.default.fileExists(atPath: url.path) else {
                    try writePNG(image, to: url)
                    if !updateGoldens {
                        XCTFail("Created missing golden \(goldenName).png — review it, commit it, then rerun.")
                    }
                    continue
                }

                let golden = try loadPNG(url)
                let diff = try compare(image, golden)
                XCTAssertLessThan(diff.meanAbsoluteError, 1.0, "\(goldenName): mean channel error too high")
                XCTAssertLessThan(diff.changedFraction, 0.005, "\(goldenName): too many changed pixels")
            }
        }
    }

    /// T-059: the opt-in Direct Way banner. Two products so the rank badge
    /// appears, and a feature scene so callouts are covered.
    func testBannerGoldenFrames() throws {
        let project = try makeBannerProject()
        let goldenDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Golden", isDirectory: true)
        try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
        let updateGoldens = FileManager.default.fileExists(
            atPath: goldenDirectory.appendingPathComponent(".update-goldens").path
        )

        for aspect in Aspect.allCases {
            let scene = project.scenes[0]
            let timeline = TimelineBuilder.build(scenes: [scene])
            let composer = FrameComposer(
                project: project,
                aspect: aspect,
                timeline: timeline,
                size: aspect.previewSize,
                useVideoFrames: false,
                language: .ko,
                channelName: "GADGETCUT",
                drawsSubtitles: true,
                counterIndex: 0,
                counterCount: project.scenes.count
            )
            let image = try XCTUnwrap(composer.render(at: scene.duration * 0.5))
            let name = "banner-\(aspect.rawValue)"
            let url = goldenDirectory.appendingPathComponent("\(name).png")

            guard !updateGoldens, FileManager.default.fileExists(atPath: url.path) else {
                try writePNG(image, to: url)
                if !updateGoldens {
                    XCTFail("Created missing golden \(name).png — review it, commit it, then rerun.")
                }
                continue
            }

            let golden = try loadPNG(url)
            let diff = try compare(image, golden)
            XCTAssertLessThan(diff.meanAbsoluteError, 1.0, "\(name): mean channel error too high")
            XCTAssertLessThan(diff.changedFraction, 0.005, "\(name): too many changed pixels")
        }
    }

    /// P1-2: the four information layouts. Korean copy exercises the wider
    /// glyphs and the number extraction used by the stat layout.
    func testLayoutGoldenFrames() throws {
        let project = try makeLayoutProject()
        let goldenDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Golden", isDirectory: true)
        try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
        let updateGoldens = FileManager.default.fileExists(
            atPath: goldenDirectory.appendingPathComponent(".update-goldens").path
        )

        for aspect in Aspect.allCases {
            for scene in project.scenes {
                guard let layout = scene.layout else { continue }
                let timeline = TimelineBuilder.build(scenes: [scene])
                let composer = FrameComposer(
                    project: project,
                    aspect: aspect,
                    timeline: timeline,
                    size: aspect.previewSize,
                    useVideoFrames: false,
                    language: .ko,
                    channelName: "GADGETCUT",
                    drawsSubtitles: true
                )
                let image = try XCTUnwrap(
                    composer.render(at: scene.duration * 0.5),
                    "layout render failed for \(layout.rawValue)-\(aspect.rawValue)"
                )
                let name = "layout-\(layout.rawValue)-\(aspect.rawValue)"
                let url = goldenDirectory.appendingPathComponent("\(name).png")

                guard !updateGoldens, FileManager.default.fileExists(atPath: url.path) else {
                    try writePNG(image, to: url)
                    if !updateGoldens {
                        XCTFail("Created missing golden \(name).png — review it, commit it, then rerun.")
                    }
                    continue
                }

                let golden = try loadPNG(url)
                let diff = try compare(image, golden)
                XCTAssertLessThan(diff.meanAbsoluteError, 1.0, "\(name): mean channel error too high")
                XCTAssertLessThan(diff.changedFraction, 0.005, "\(name): too many changed pixels")
            }
        }
    }

    // MARK: Fixture

    private func makeBannerProject() throws -> Project {
        let heroURL = try XCTUnwrap(
            TestFixtures.mediaURL("product-hero", extension: "jpg"),
            "test fixture media missing"
        )
        var hero = MediaAsset(localPath: heroURL.path, kind: .image)
        hero.status = .ready
        hero.pixelWidth = 1200
        hero.pixelHeight = 1200
        hero.fileName = "product-hero.jpg"

        var first = Product(source: TestFixtures.payload, media: [hero])
        first.source.title = "UHOMEBUY 800W 10포트 충전기 | KR 플러그"
        first.source.priceText = "32,300원"
        var second = Product(source: TestFixtures.payload, media: [hero])
        second.source.title = "ASOMETECH 140W 충전 스테이션"
        second.source.priceText = "$46.10"

        var scene = Scene(
            productID: first.id,
            kind: .feature,
            text: "PD 3.0, QC 3.0, PPS등 주요 고속 충전 프로토콜을 지원해서 대부분의 기기에서 사용가능해요.",
            keyword: nil,
            mediaID: hero.id,
            duration: 3
        )
        scene.motion = .none
        scene.transition = .cut

        var project = Project(
            title: "가젯 충전기 Top 2",
            products: [first, second],
            scenes: [scene]
        )
        for aspect in Aspect.allCases {
            project.subtitle.setStyle(.preset(StylePreset.directWay.id, aspect: aspect), for: aspect)
        }
        var overlay = OverlaySettings.bannerDefault
        overlay.priceTemplate = "약 {price} · 추가할인"
        project.overlay = overlay
        return project
    }

    private func makeLayoutProject() throws -> Project {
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

        let layoutScenes: [(SceneLayout, String)] = [
            (.specCard, "한 번에 여덟 대를 충전하는 140W 데스크 충전기."),
            (.comparison, "포트마다 PD 3.1을 지원해요. 노트북도 직결됩니다."),
            (.statHighlight, "140W 고속 충전, 30분이면 노트북이 80%까지 차요."),
            (.topHook, "이 가격에 140W 8포트라고?")
        ]
        let scenes = layoutScenes.map { layout, text -> Scene in
            var scene = Scene(
                productID: product.id,
                kind: .feature,
                text: text,
                mediaID: hero.id,
                duration: 3
            )
            scene.layout = layout
            scene.motion = .none
            scene.transition = .cut
            return scene
        }
        return Project(
            title: "ASOMETECH 140W 충전 스테이션",
            products: [product],
            scenes: scenes
        )
    }

    private func makeCardProject() throws -> Project {
        let heroURL = try XCTUnwrap(
            TestFixtures.mediaURL("product-hero", extension: "jpg"),
            "test fixture media missing"
        )
        var hero = MediaAsset(localPath: heroURL.path, kind: .image)
        hero.status = .ready
        hero.pixelWidth = 1200
        hero.pixelHeight = 1200
        hero.fileName = "product-hero.jpg"

        let product = Product(source: TestFixtures.payload, media: [hero])
        return Project(
            title: "ASOMETECH 140W 충전 스테이션",
            products: [product],
            scenes: []
        )
    }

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

        let product = Product(source: TestFixtures.payload, media: [hero])
        let scenes = cases.map { item -> Scene in
            var scene = Scene(
                productID: product.id,
                kind: item.kind,
                text: item.text,
                keyword: item.keyword,
                mediaID: hero.id,
                duration: 3
            )
            scene.motion = .none
            scene.transition = .cut
            return scene
        }
        return Project(
            title: "ASOMETECH 140W 충전 스테이션",
            products: [product],
            scenes: scenes
        )
    }

    // MARK: PNG / diff

    private struct Diff {
        let meanAbsoluteError: Double
        let changedFraction: Double
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }

    private func loadPNG(_ url: URL) throws -> CGImage {
        let data = try Data(contentsOf: url)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
        return try XCTUnwrap(rep.cgImage)
    }

    private func compare(_ lhs: CGImage, _ rhs: CGImage) throws -> Diff {
        XCTAssertEqual(lhs.width, rhs.width)
        XCTAssertEqual(lhs.height, rhs.height)
        let a = try pixels(lhs)
        let b = try pixels(rhs)
        guard a.count == b.count else { return Diff(meanAbsoluteError: 255, changedFraction: 1) }

        var channelError = 0
        var changed = 0
        let pixelCount = lhs.width * lhs.height
        for index in stride(from: 0, to: a.count, by: 4) {
            let dr = abs(Int(a[index]) - Int(b[index]))
            let dg = abs(Int(a[index + 1]) - Int(b[index + 1]))
            let db = abs(Int(a[index + 2]) - Int(b[index + 2]))
            channelError += dr + dg + db
            if max(dr, max(dg, db)) > 8 { changed += 1 }
        }
        let mae = Double(channelError) / Double(max(pixelCount * 3, 1))
        return Diff(meanAbsoluteError: mae, changedFraction: Double(changed) / Double(max(pixelCount, 1)))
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
