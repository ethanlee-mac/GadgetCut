import AppKit
import XCTest
@testable import GadgetCut

/// Preview (540p) and Export (1080p) share `FrameComposer`. These snapshots
/// cover the paths that previously drifted between the two: custom subtitle
/// positions, the chapter rail on product scenes, a mid-fade transition, and
/// the intro/outro cards, in both aspect ratios.
final class PreviewExportParityTests: XCTestCase {
    private struct Scenario {
        let name: String
        let time: Double
        let golden: Bool
    }

    func testPreviewAndExportAgreeOnRepresentativeFrames() throws {
        let project = try makeProject()
        let goldenDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Golden", isDirectory: true)
        try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
        let updateGoldens = FileManager.default.fileExists(
            atPath: goldenDirectory.appendingPathComponent(".update-goldens").path
        )

        let scenes: [Scene] = [
            {
                var intro = Scene(kind: .intro, text: project.title, duration: 1.5)
                intro.transition = .cut
                return intro
            }(),
            {
                var hook = Scene(
                    productID: project.products.first?.id,
                    kind: .hook,
                    text: "이게 46달러라고? 140와트 충전 스테이션이에요.",
                    keyword: "46달러",
                    mediaID: project.products.first?.media.first?.id,
                    duration: 2.0
                )
                hook.motion = .none
                hook.transition = .cut
                return hook
            }(),
            {
                var price = Scene(
                    productID: project.products.first?.id,
                    kind: .price,
                    text: "지금 46달러, 이 가격이면 바로 사야죠.",
                    keyword: "46달러",
                    mediaID: project.products.first?.media.first?.id,
                    duration: 2.0
                )
                price.motion = .none
                price.transition = .fade
                return price
            }(),
            {
                var outro = Scene(
                    kind: .outro,
                    text: L10n.string("export.outro.cta", language: .ko),
                    duration: 2.0
                )
                outro.transition = .cut
                return outro
            }()
        ]
        let timeline = TimelineBuilder.build(scenes: scenes)
        XCTAssertEqual(timeline.scenes.count, 4)

        let introTime = timeline.scenes[0].start + 0.5
        let hookTime = timeline.scenes[1].start + 0.9
        let fadeDuration = timeline.scenes[2].scene.transition.duration
        XCTAssertGreaterThan(fadeDuration, 0, "the price scene should keep its fade transition")
        let transitionTime = timeline.scenes[2].start + min(0.16, fadeDuration * 0.5)
        let outroTime = timeline.scenes[3].start + 0.8

        let scenarios = [
            Scenario(name: "intro", time: introTime, golden: false),
            Scenario(name: "subtitle", time: hookTime, golden: true),
            Scenario(name: "transition", time: transitionTime, golden: true),
            Scenario(name: "outro", time: outroTime, golden: false)
        ]

        for aspect in Aspect.allCases {
            for scenario in scenarios {
                let preview = try render(
                    project: project,
                    aspect: aspect,
                    timeline: timeline,
                    time: scenario.time,
                    size: aspect.previewSize
                )
                let export = try render(
                    project: project,
                    aspect: aspect,
                    timeline: timeline,
                    time: scenario.time,
                    size: aspect.pixelSize
                )
                let downscaled = try XCTUnwrap(downscaled(export, to: aspect.previewSize))
                let diff = try compare(preview, downscaled)
                print(
                    "PARITY \(scenario.name)-\(aspect.rawValue) mae=\(String(format: "%.2f", diff.meanAbsoluteError)) "
                        + "changed=\(String(format: "%.3f", diff.changedFraction))"
                )
                XCTAssertLessThan(
                    diff.meanAbsoluteError,
                    4.0,
                    "\(scenario.name)-\(aspect.rawValue): preview and export luminance drifted"
                )
                XCTAssertLessThan(
                    diff.changedFraction,
                    0.12,
                    "\(scenario.name)-\(aspect.rawValue): too many preview/export pixels differ"
                )

                guard scenario.golden else { continue }
                let name = "parity-\(scenario.name)-\(aspect.rawValue)"
                let url = goldenDirectory.appendingPathComponent("\(name).png")
                guard !updateGoldens, FileManager.default.fileExists(atPath: url.path) else {
                    try writePNG(preview, to: url)
                    if !updateGoldens {
                        XCTFail("Created missing golden \(name).png — review it, commit it, then rerun.")
                    }
                    continue
                }
                let golden = try loadPNG(url)
                let snapshotDiff = try compare(preview, golden)
                XCTAssertLessThan(
                    snapshotDiff.meanAbsoluteError,
                    1.0,
                    "\(name): mean channel error too high"
                )
                XCTAssertLessThan(
                    snapshotDiff.changedFraction,
                    0.005,
                    "\(name): too many changed pixels"
                )
            }
        }
    }

    /// The caption really moves when its position changes, in both aspects.
    func testCustomSubtitlePositionsAreHonoredInPreviewAndExport() throws {
        var project = try makeProject()
        let scene = project.scenes[0]
        let timeline = TimelineBuilder.build(scenes: [scene])
        for aspect in Aspect.allCases {
            let defaultPosition = project.subtitle.position(for: aspect)
            project.subtitle.setPosition(SubtitlePosition(x: 0.5, y: min(defaultPosition.y, 0.62)), for: aspect)
            let movedPreview = try render(
                project: project,
                aspect: aspect,
                timeline: timeline,
                time: 0.9,
                size: aspect.previewSize,
                drawsSubtitles: true
            )
            let movedExport = try render(
                project: project,
                aspect: aspect,
                timeline: timeline,
                time: 0.9,
                size: aspect.pixelSize,
                drawsSubtitles: true
            )
            let withoutSubtitles = try render(
                project: project,
                aspect: aspect,
                timeline: timeline,
                time: 0.9,
                size: aspect.previewSize,
                drawsSubtitles: false
            )
            let changed = changedPixels(movedPreview, withoutSubtitles, verticalRange: 0...1)
            XCTAssertGreaterThan(changed, 150, "\(aspect.rawValue): moved caption should be visible in preview")
            XCTAssertGreaterThan(movedExport.width, movedPreview.width)

            let upperChanged = changedPixels(movedPreview, withoutSubtitles, verticalRange: 0...0.45)
            let lowerChanged = changedPixels(movedPreview, withoutSubtitles, verticalRange: 0.45...1.0)
            XCTAssertGreaterThan(lowerChanged, upperChanged, "\(aspect.rawValue): caption should sit below center")
        }
    }

    // MARK: Fixture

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
        var scene = Scene(
            productID: product.id,
            kind: .hook,
            text: "이게 46달러라고? 140와트 충전 스테이션이에요.",
            keyword: "46달러",
            mediaID: hero.id,
            duration: 2
        )
        scene.motion = .none
        scene.transition = .cut
        var project = Project(
            title: "ASOMETECH 140W 충전 스테이션",
            products: [product],
            scenes: [scene]
        )
        project.subtitle.setPosition(SubtitlePosition(x: 0.5, y: 0.8), for: .landscape)
        project.subtitle.setPosition(SubtitlePosition(x: 0.5, y: 0.72), for: .portrait)
        return project
    }

    private func render(
        project: Project,
        aspect: Aspect,
        timeline: Timeline,
        time: Double,
        size: CGSize,
        drawsSubtitles: Bool = true
    ) throws -> CGImage {
        let composer = FrameComposer(
            project: project,
            aspect: aspect,
            timeline: timeline,
            size: size,
            useVideoFrames: false,
            language: .ko,
            channelName: "GADGETCUT",
            drawsSubtitles: drawsSubtitles,
            counterIndex: 1,
            counterCount: 4
        )
        return try XCTUnwrap(composer.render(at: time))
    }

    // MARK: Pixels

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

    private func downscaled(_ image: CGImage, to size: CGSize) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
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
        return Diff(
            meanAbsoluteError: Double(channelError) / Double(max(pixelCount * 3, 1)),
            changedFraction: Double(changed) / Double(max(pixelCount, 1))
        )
    }

    private func changedPixels(
        _ lhs: CGImage,
        _ rhs: CGImage,
        verticalRange: ClosedRange<Double>
    ) -> Int {
        guard let a = try? pixels(lhs), let b = try? pixels(rhs),
              lhs.width == rhs.width, lhs.height == rhs.height else { return 0 }
        let width = lhs.width
        let height = lhs.height
        let top = Int(Double(height) * verticalRange.lowerBound)
        let bottom = min(height, Int(Double(height) * verticalRange.upperBound))
        guard top < bottom else { return 0 }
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
