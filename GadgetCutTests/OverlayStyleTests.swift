import AppKit
import XCTest
@testable import GadgetCut

/// T-059: the Direct Way-style caption and information banner. The overlay is
/// opt-in so old projects must keep their exact pixels.
final class OverlayStyleTests: XCTestCase {
    func testLegacyProjectWithoutOverlayDecodesAsMinimal() throws {
        let project = Project(title: "Legacy", products: [], scenes: [])
        let data = try JSONEncoder().encode(project)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["overlay"], "nil overlay must be omitted from JSON")

        // Simulate a project saved before T-059.
        json.removeValue(forKey: "overlay")
        let legacy = try JSONDecoder().decode(
            Project.self,
            from: JSONSerialization.data(withJSONObject: json)
        )
        XCTAssertNil(legacy.overlay)
        let resolved = legacy.overlay ?? OverlaySettings.minimalDefault
        XCTAssertEqual(resolved.style, .minimal)
        XCTAssertTrue(resolved.showsCounter)
    }

    func testDirectWayPresetPairsBannerWithLongCaption() {
        let preset = StylePreset.named(StylePreset.directWay.id)
        XCTAssertEqual(preset.defaultOverlay, .banner)
        XCTAssertEqual(StylePreset.all.count, 4)

        let landscape = SubtitleStyle.preset(StylePreset.directWay.id, aspect: .landscape)
        XCTAssertEqual(landscape.fontSize, 40)
        XCTAssertEqual(landscape.maxWidthRatio, 0.95, accuracy: 0.001)
        XCTAssertEqual(landscape.keywordHex, landscape.fillHex)
        XCTAssertEqual(SubtitleStyle.preset(StylePreset.directWay.id, aspect: .portrait).fontSize, 46)
    }

    func testPriceLineTokenAndVerbatimTemplate() {
        var overlay = OverlaySettings.bannerDefault
        overlay.priceTemplate = "약 {price} · 추가할인"
        XCTAssertEqual(overlay.priceLine(for: "32,300원"), "약 32,300원 · 추가할인")

        overlay.priceTemplate = "오늘만 이 가격"
        XCTAssertEqual(overlay.priceLine(for: "32,300원"), "오늘만 이 가격")

        overlay.priceTemplate = "   "
        XCTAssertNil(overlay.priceLine(for: "32,300원"))

        overlay.priceTemplate = "{price}"
        XCTAssertNil(overlay.priceLine(for: "—"))
        XCTAssertNil(overlay.priceLine(for: ""))
    }

    func testCalloutLabelsKeepShortHeads() {
        let labels = NarrationText.calloutLabels(features: [
            "140W total output with PD 3.1",
            "7 USB-C + 1 USB-A, 8-in-1",
            "Less Heat",
            "Less Heat",
            "Compact Size"
        ])
        XCTAssertEqual(labels, ["140W total output", "7 USB-C + 1 USB-A", "Less Heat"])

        // A full Korean sentence has no 22-character head, so the first comma
        // clause is the only safe label.
        XCTAssertEqual(
            NarrationText.calloutLabels(features: [
                "PD 3.0, QC 3.0, PPS등 주요 고속 충전 프로토콜을 지원해서 대부분의 기기에서 사용가능해요."
            ]),
            ["PD 3.0"]
        )

        XCTAssertTrue(NarrationText.calloutLabels(features: ["OK", "124", " "]).isEmpty)
    }

    func testBannerOverlayChangesTopRegionAndKeepsCaption() throws {
        let project = try makeProject()
        var banner = project
        banner.overlay = .bannerDefault

        let minimalFrame = try render(project)
        let bannerFrame = try render(banner)

        let top = try changedPixels(minimalFrame, bannerFrame, verticalRange: 0.02...0.32)
        XCTAssertGreaterThan(top, 500, "banner should replace the title/marketplace row")

        // The caption and chapter rail live below 0.60; neither may move.
        let bottom = try changedPixels(minimalFrame, bannerFrame, verticalRange: 0.60...0.98)
        XCTAssertEqual(bottom, 0, "banner mode must not move the caption or rail")
    }

    func testBannerHidesCounter() throws {
        var project = try makeProject()
        project.overlay = .bannerDefault

        let first = try render(project, counterIndex: 0, counterCount: 7)
        let second = try render(project, counterIndex: 4, counterCount: 7)
        let counterBand = try changedPixels(first, second, verticalRange: 0.05...0.12)
        XCTAssertEqual(counterBand, 0, "banner mode hides the 01 / N counter")
    }

    // MARK: Review renders

    /// Opt-in 1080p stills for visual review:
    /// `GADGETCUT_WRITE_BANNER_PREVIEW=1` xcodebuild test ...
    /// Writes to `~/Pictures/GadgetCut/banner-preview/`.
    func testWriteBannerPreviewPNGsWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["GADGETCUT_WRITE_BANNER_PREVIEW"] == "1" else {
            throw XCTSkip("set GADGETCUT_WRITE_BANNER_PREVIEW=1 to write review PNGs")
        }
        let project = try makeRoundupProject()
        let directory = URL(fileURLWithPath: NSString(string: "~/Pictures/GadgetCut/banner-preview").expandingTildeInPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for aspect in Aspect.allCases {
            for index in [0, 2] {
                let scene = project.scenes[index]
                let timeline = TimelineBuilder.build(scenes: [scene])
                let composer = FrameComposer(
                    project: project,
                    aspect: aspect,
                    timeline: timeline,
                    size: aspect.pixelSize,
                    useVideoFrames: false,
                    language: .ko,
                    channelName: "GADGETCUT",
                    drawsSubtitles: true,
                    counterIndex: index,
                    counterCount: project.scenes.count
                )
                let image = try XCTUnwrap(composer.render(at: scene.duration * 0.5))
                let rep = NSBitmapImageRep(cgImage: image)
                let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                try data.write(to: directory.appendingPathComponent("banner-\(index)-\(aspect.rawValue).png"))
            }
        }
    }

    // MARK: Fixture / pixels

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
        product.source.priceText = "$46.10"
        var scene = Scene(
            productID: product.id,
            kind: .feature,
            text: "PD 3.0, QC 3.0, PPS를 지원해요.",
            keyword: "PD 3.0",
            mediaID: hero.id,
            duration: 3
        )
        scene.motion = .none
        scene.transition = .cut
        return Project(title: "Banner test", products: [product], scenes: [scene])
    }

    private func makeRoundupProject() throws -> Project {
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
        first.source.features = ["Less Heat", "Compact Size", "Higher Efficiency"]

        var second = Product(source: TestFixtures.payload, media: [hero])
        second.source.title = "ASOMETECH 140W 충전 스테이션"
        second.source.priceText = "$46.10"
        second.source.features = ["140W total output with PD 3.1", "7 USB-C + 1 USB-A, 8-in-1"]

        var feature = Scene(
            productID: first.id,
            kind: .feature,
            text: "PD 3.0, QC 3.0, PPS등 주요 고속 충전 프로토콜을 지원해서 대부분의 기기에서 사용가능해요.",
            keyword: nil,
            mediaID: hero.id,
            duration: 3
        )
        feature.motion = .none
        feature.transition = .cut

        var price = Scene(
            productID: second.id,
            kind: .price,
            text: "지금 46달러, 이 가격이면 바로 사야죠.",
            keyword: "46달러",
            mediaID: hero.id,
            duration: 3
        )
        price.motion = .none
        price.transition = .cut

        var cta = Scene(
            kind: .cta,
            text: "링크는 설명란에 있어요. 지금 확인하세요.",
            keyword: "설명란",
            mediaID: hero.id,
            duration: 3
        )
        cta.motion = .none
        cta.transition = .cut

        var project = Project(
            title: "가젯 충전기 Top 2",
            products: [first, second],
            scenes: [feature, price, cta]
        )
        for aspect in Aspect.allCases {
            project.subtitle.setStyle(.preset(StylePreset.directWay.id, aspect: aspect), for: aspect)
        }
        var overlay = OverlaySettings.bannerDefault
        overlay.priceTemplate = "약 {price} · 추가할인"
        project.overlay = overlay
        return project
    }

    private func render(
        _ project: Project,
        counterIndex: Int = 0,
        counterCount: Int = 1
    ) throws -> CGImage {
        let scene = project.scenes[0]
        let timeline = TimelineBuilder.build(scenes: [scene])
        let composer = FrameComposer(
            project: project,
            aspect: .landscape,
            timeline: timeline,
            size: Aspect.landscape.previewSize,
            useVideoFrames: false,
            language: .ko,
            channelName: "GADGETCUT",
            drawsSubtitles: true,
            counterIndex: counterIndex,
            counterCount: counterCount
        )
        return try XCTUnwrap(composer.render(at: 0.5))
    }

    private func changedPixels(
        _ lhs: CGImage,
        _ rhs: CGImage,
        verticalRange: ClosedRange<Double>
    ) throws -> Int {
        let a = try pixels(lhs)
        let b = try pixels(rhs)
        XCTAssertEqual(lhs.width, rhs.width)
        XCTAssertEqual(lhs.height, rhs.height)
        let width = lhs.width
        let height = lhs.height
        let top = Int(Double(height) * verticalRange.lowerBound)
        let bottom = Int(Double(height) * verticalRange.upperBound)
        var changed = 0
        for y in top..<bottom {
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
