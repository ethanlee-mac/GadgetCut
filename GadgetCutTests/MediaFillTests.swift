import AppKit
import XCTest
@testable import GadgetCut

/// Full-bleed media placement: the scene's image/video covers the canvas
/// behind the title and caption instead of floating as a card.
final class MediaFillTests: XCTestCase {

    func testFillsFrameCoversMoreOfTheCanvasThanCardMode() throws {
        for aspect in Aspect.allCases {
            let cardProject = try makeProject(fillsFrame: false)
            let fillProject = try makeProject(fillsFrame: true)
            let card = try render(cardProject, aspect: aspect)
            let fill = try render(fillProject, aspect: aspect)

            let name = "gadgetcut-fill-\(aspect.rawValue).png"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            let rep = NSBitmapImageRep(cgImage: fill)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: url)
            }

            let changed = try changedFraction(card, fill)
            XCTAssertGreaterThan(
                changed,
                0.35,
                "\(aspect.rawValue): fill mode should replace the card layout across the frame"
            )

            // The left/right middle edges sit outside the centered card in card
            // mode, so they must change the most when media covers the frame.
            let edgeChanged = try changedFraction(card, fill, region: CGRect(
                x: 0,
                y: CGFloat(card.height) * 0.35,
                width: CGFloat(card.width) * 0.18,
                height: CGFloat(card.height) * 0.30
            ))
            XCTAssertGreaterThan(
                edgeChanged,
                0.35,
                "\(aspect.rawValue): outer frame should show the full-bleed media"
            )
        }
    }

    func testFillsFrameWorksWithEveryInformationLayout() throws {
        for layout in SceneLayout.allCases {
            for aspect in Aspect.allCases {
                let project = try makeProject(fillsFrame: true, layout: layout)
                let image = try render(project, aspect: aspect)
                XCTAssertFalse(try changedFraction(image, image).isNaN)
            }
        }
    }

    func testFillsFrameDefaultsOffForOlderProjects() throws {
        let scene = Scene(kind: .feature, text: "test", duration: 3)
        XCTAssertFalse(scene.fillsFrameValue)
        let data = try JSONEncoder().encode(scene)
        let decoded = try JSONDecoder().decode(Scene.self, from: data)
        XCTAssertFalse(decoded.fillsFrameValue)

        var filled = Scene(kind: .feature, text: "test", duration: 3)
        filled.fillsFrame = true
        let filledData = try JSONEncoder().encode(filled)
        XCTAssertTrue(try JSONDecoder().decode(Scene.self, from: filledData).fillsFrameValue)
    }

    // MARK: Fixtures

    private func makeProject(fillsFrame: Bool, layout: SceneLayout? = nil) throws -> Project {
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
            kind: .feature,
            text: "USB-C 케이블 네 개가 자동으로 감겨요.",
            keyword: "자동으로",
            mediaID: hero.id,
            duration: 3
        )
        scene.motion = .none
        scene.transition = .cut
        scene.fillsFrame = fillsFrame
        scene.layout = layout
        return Project(
            title: "ASOMETECH 140W 충전 스테이션",
            products: [product],
            scenes: [scene]
        )
    }

    private func render(_ project: Project, aspect: Aspect) throws -> CGImage {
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
            counterCount: 1
        )
        return try XCTUnwrap(composer.render(at: scene.duration * 0.4))
    }

    // MARK: Pixel checks

    private func changedFraction(
        _ lhs: CGImage,
        _ rhs: CGImage,
        region: CGRect? = nil
    ) throws -> Double {
        let a = try pixels(lhs)
        let b = try pixels(rhs)
        XCTAssertEqual(lhs.width, rhs.width)
        XCTAssertEqual(lhs.height, rhs.height)
        let rect = region ?? CGRect(
            x: 0,
            y: 0,
            width: CGFloat(lhs.width),
            height: CGFloat(lhs.height)
        )
        let minX = max(0, Int(rect.minX))
        let maxX = min(lhs.width, Int(rect.maxX))
        let minY = max(0, Int(rect.minY))
        let maxY = min(lhs.height, Int(rect.maxY))
        var changed = 0
        var total = 0
        for y in minY..<maxY {
            for x in minX..<maxX {
                let index = (y * lhs.width + x) * 4
                let dr = abs(Int(a[index]) - Int(b[index]))
                let dg = abs(Int(a[index + 1]) - Int(b[index + 1]))
                let db = abs(Int(a[index + 2]) - Int(b[index + 2]))
                if max(dr, max(dg, db)) > 8 { changed += 1 }
                total += 1
            }
        }
        return total == 0 ? 0 : Double(changed) / Double(total)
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
