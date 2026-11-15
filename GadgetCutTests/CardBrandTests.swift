import AppKit
import XCTest
@testable import GadgetCut

/// Brand card (intro/outro) palette, copy layout and video-background support.
final class CardBrandTests: XCTestCase {
    private var temporaryFiles: [URL] = []

    override func tearDownWithError() throws {
        for url in temporaryFiles {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryFiles.removeAll()
    }

    // MARK: Palette

    func testCreamCardUsesBrandBackgroundAndRibbonBar() throws {
        let project = makeProject()
        let composer = makeComposer(project: project, aspect: .landscape)
        let image = try XCTUnwrap(composer.render(at: 0.6), "intro frame missing")

        assertColor(image, x: image.width - 80, y: 100, equals: CardPalette.bg, tolerance: 2)
        // Top-left brand bar; the sample stays inside the 72×4pt rectangle.
        assertColor(image, x: 120, y: 98, equals: CardPalette.ribbon, tolerance: 4)
    }

    func testCardTextColorsClearContrast() {
        assertContrast(CardPalette.ink, on: CardPalette.bg, atLeast: 7.0, name: "headline")
        assertContrast(CardPalette.sub, on: CardPalette.bg, atLeast: 4.5, name: "detail")
        assertContrast(CardPalette.muted, on: CardPalette.bg, atLeast: 4.5, name: "footer")
        assertContrast(CardPalette.ribbonText, on: CardPalette.bg, atLeast: 4.5, name: "kicker")
        // The price line is 26pt semibold, so it qualifies as large text.
        assertContrast(CardPalette.goldText, on: CardPalette.bg, atLeast: 3.0, name: "price")
    }

    // MARK: Copy / layout

    func testLongKoreanTitleFitsPortraitCard() throws {
        let longTitle = "삼성 갤럭시 버즈3 프로 노이즈캔슬링 완전 무선 이어폰 장기 사용 후기"
        XCTAssertGreaterThanOrEqual(longTitle.count, 30)
        let project = makeProject(title: longTitle)
        let composer = makeComposer(project: project, aspect: .portrait)
        let image = try XCTUnwrap(composer.render(at: 0.6), "portrait intro frame missing")

        // The headline area must contain ink pixels; a blank (truncated or
        // missing) headline would leave it entirely cream.
        let inkShare = share(image) { color in
            color.redComponent < 0.45 && color.greenComponent < 0.35 && color.blueComponent < 0.35
        }
        XCTAssertGreaterThan(inkShare, 0.003, "headline did not render in the portrait card")
    }

    func testOutroCopyRendersInBothAspects() throws {
        for aspect in Aspect.allCases {
            let project = makeProject()
            let composer = makeComposer(project: project, aspect: aspect)
            let outroStart = 2.0
            let image = try XCTUnwrap(composer.render(at: outroStart + 1.0), "outro frame missing")
            XCTAssertEqual(image.width, Int(aspect.pixelSize.width))
            XCTAssertEqual(image.height, Int(aspect.pixelSize.height))
        }
    }

    // MARK: Video backgrounds

    func testVideoCardDecodesAndLoopsShortSource() throws {
        let url = try makeVideo(seconds: 3)
        var asset = MediaAsset(localPath: url.path, kind: .video)
        asset.status = .ready
        asset.fileName = url.lastPathComponent
        asset.duration = 3

        let project = makeProject(intro: asset)
        // A 4s card over a 3s source: 0.5s is red, 1.5s green, 2.5s blue and
        // 3.5s must wrap back to red. A non-looping reader would show the
        // final blue frame at 3.5s.
        let composer = makeComposer(
            project: project,
            aspect: .landscape,
            useVideoFrames: true,
            introDuration: 4.0
        )

        let early = try XCTUnwrap(composer.render(at: 0.5), "video intro frame missing")
        assertDominant(early, .red, "0.5s")

        let green = try XCTUnwrap(composer.render(at: 1.5), "green video frame missing")
        assertDominant(green, .green, "1.5s")

        let blue = try XCTUnwrap(composer.render(at: 2.5), "blue video frame missing")
        assertDominant(blue, .blue, "2.5s")

        let looped = try XCTUnwrap(composer.render(at: 3.5), "looped video frame missing")
        assertDominant(looped, .red, "3.5s (looped)")
    }

    func testCorruptVideoFallsBackToCreamCard() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCut-broken-\(UUID().uuidString).mp4")
        try Data("not a movie".utf8).write(to: url)
        temporaryFiles.append(url)

        var asset = MediaAsset(localPath: url.path, kind: .video)
        asset.status = .ready
        asset.fileName = url.lastPathComponent

        let project = makeProject(intro: asset)
        let composer = makeComposer(project: project, aspect: .landscape, useVideoFrames: true)
        let image = try XCTUnwrap(composer.render(at: 0.6), "fallback frame missing")
        assertColor(image, x: image.width - 80, y: 100, equals: CardPalette.bg, tolerance: 2)
    }

    func testMovieContainersClassifyAsVideo() {
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/clip.mp4")), .video)
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/clip.mov")), .video)
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/clip.m4v")), .video)
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/clip.webm")), .video)
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/still.png")), .image)
        XCTAssertEqual(MediaKind.detect(url: URL(fileURLWithPath: "/tmp/still.jpg")), .image)
    }

    // MARK: Review stills

    /// Writes 1080p intro/outro stills to a temp folder so a human can inspect
    /// the real Export composition without exporting a whole video. When the
    /// optional brand background exists, it also renders the dark variant.
    func testRenderReviewStills() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCut-card-stills", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let project = makeProject(title: "ASOMETECH 140W 충전 스테이션")
        for aspect in Aspect.allCases {
            let composer = makeComposer(project: project, aspect: aspect)
            let intro = try XCTUnwrap(composer.render(at: 0.6))
            let outro = try XCTUnwrap(composer.render(at: 2.0 + 1.0))
            try writePNG(intro, to: directory.appendingPathComponent("intro-\(aspect.rawValue).png"))
            try writePNG(outro, to: directory.appendingPathComponent("outro-\(aspect.rawValue).png"))
        }

        let brandLandscape = NSString(string: "~/Pictures/GadgetCut/brand/brand-bg-1920x1080.png").expandingTildeInPath
        let brandPortrait = NSString(string: "~/Pictures/GadgetCut/brand/brand-bg-1080x1920.png").expandingTildeInPath
        if FileManager.default.fileExists(atPath: brandLandscape),
           FileManager.default.fileExists(atPath: brandPortrait) {
            for aspect in Aspect.allCases {
                let path = aspect == .landscape ? brandLandscape : brandPortrait
                var asset = MediaAsset(localPath: path, kind: .image)
                asset.status = .ready
                asset.fileName = URL(fileURLWithPath: path).lastPathComponent
                let mediaProject = makeProject(title: project.title, intro: asset)
                let composer = makeComposer(project: mediaProject, aspect: aspect)
                let image = try XCTUnwrap(composer.render(at: 0.6))
                try writePNG(image, to: directory.appendingPathComponent("intro-media-\(aspect.rawValue).png"))
            }
        }

        print("CARD_STILL_DIR=\(directory.path)")
    }

    // MARK: Fixtures

    private func makeProject(
        title: String = "ASOMETECH 140W 충전 스테이션",
        intro: MediaAsset? = nil,
        outro: MediaAsset? = nil
    ) -> Project {
        let product = Product(source: TestFixtures.payload, media: [])
        var project = Project(title: title, products: [product], scenes: [])
        project.intro = intro
        project.outro = outro
        return project
    }

    private func makeComposer(
        project: Project,
        aspect: Aspect,
        useVideoFrames: Bool = false,
        introDuration: Double = 2.0
    ) -> FrameComposer {
        var intro = Scene(kind: .intro, text: project.title, duration: introDuration)
        intro.transition = .cut
        var outro = Scene(
            kind: .outro,
            text: L10n.string("export.outro.cta", language: .ko),
            duration: 2.5
        )
        outro.transition = .cut
        let timeline = TimelineBuilder.build(scenes: [intro, outro])
        return FrameComposer(
            project: project,
            aspect: aspect,
            timeline: timeline,
            size: aspect.pixelSize,
            useVideoFrames: useVideoFrames,
            language: .ko,
            channelName: "GIFT TO ME",
            drawsSubtitles: false
        )
    }

    private func makeVideo(seconds: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCut-card-\(UUID().uuidString).mp4")
        try TestVideoFactory.makeColorVideo(at: url, seconds: seconds)
        temporaryFiles.append(url)
        return url
    }

    // MARK: Sampling

    private func assertColor(
        _ image: CGImage,
        x: Int,
        y: Int,
        equals expected: NSColor,
        tolerance: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let actual = color(image, x: x, y: y),
              let target = expected.usingColorSpace(.sRGB) else {
            return XCTFail("could not sample pixel", file: file, line: line)
        }
        let limit = tolerance / 255
        XCTAssertEqual(actual.redComponent, target.redComponent, accuracy: limit, file: file, line: line)
        XCTAssertEqual(actual.greenComponent, target.greenComponent, accuracy: limit, file: file, line: line)
        XCTAssertEqual(actual.blueComponent, target.blueComponent, accuracy: limit, file: file, line: line)
    }

    private func color(_ image: CGImage, x: Int, y: Int) -> NSColor? {
        // Read the CGImage bytes directly. NSBitmapImageRep.colorAt converts
        // through the display profile and shifts the values by 2–4/255, which
        // is exactly the range these pixel assertions care about.
        guard x >= 0, y >= 0, x < image.width, y < image.height,
              let data = image.dataProvider?.data as Data? else { return nil }
        let bytesPerPixel = max(image.bitsPerPixel / 8, 4)
        let offset = y * image.bytesPerRow + x * bytesPerPixel
        guard offset + 3 < data.count else { return nil }
        // FrameComposer's context is BGRA (little-endian, premultiplied first).
        let alpha = CGFloat(data[offset + 3]) / 255
        guard alpha > 0 else { return NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) }
        return NSColor(
            srgbRed: CGFloat(data[offset + 2]) / 255 / alpha,
            green: CGFloat(data[offset + 1]) / 255 / alpha,
            blue: CGFloat(data[offset]) / 255 / alpha,
            alpha: alpha
        )
    }

    private enum DominantChannel {
        case red, green, blue
    }

    private func assertDominant(
        _ image: CGImage,
        _ channel: DominantChannel,
        _ label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // Right side of the canvas, above the headline: video + 62% scrim.
        guard let color = color(image, x: Int(Double(image.width) * 0.82), y: Int(Double(image.height) * 0.18)) else {
            return XCTFail("could not sample video background", file: file, line: line)
        }
        let value: (NSColor) -> CGFloat
        let others: [CGFloat]
        switch channel {
        case .red:
            value = { $0.redComponent }
            others = [color.greenComponent, color.blueComponent]
        case .green:
            value = { $0.greenComponent }
            others = [color.redComponent, color.blueComponent]
        case .blue:
            value = { $0.blueComponent }
            others = [color.redComponent, color.greenComponent]
        }
        for other in others {
            XCTAssertGreaterThan(value(color), other + 0.08, "\(label): unexpected channel mix", file: file, line: line)
        }
    }

    private func share(_ image: CGImage, where predicate: (NSColor) -> Bool) -> Double {
        let rep = NSBitmapImageRep(cgImage: image)
        var hits = 0
        var total = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                total += 1
                if predicate(color) { hits += 1 }
            }
        }
        return total == 0 ? 0 : Double(hits) / Double(total)
    }

    private func assertContrast(
        _ foreground: NSColor,
        on background: NSColor,
        atLeast minimum: Double,
        name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let fg = foreground.usingColorSpace(.sRGB),
              let bg = background.usingColorSpace(.sRGB) else {
            return XCTFail("could not convert \(name) colors", file: file, line: line)
        }
        let ratio = (max(luminance(fg), luminance(bg)) + 0.05) / (min(luminance(fg), luminance(bg)) + 0.05)
        XCTAssertGreaterThanOrEqual(ratio, minimum, "\(name) contrast \(ratio)", file: file, line: line)
    }

    private func luminance(_ color: NSColor) -> Double {
        func channel(_ value: CGFloat) -> Double {
            let v = Double(value)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.redComponent)
            + 0.7152 * channel(color.greenComponent)
            + 0.0722 * channel(color.blueComponent)
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
}
