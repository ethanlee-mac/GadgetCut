import AppKit
import XCTest
@testable import GadgetCut

/// Confirms the composer actually picks a different caption chunk over time
/// while the rest of the frame stays put. This is the contract the preview
/// overlay and Export rely on.
final class WordCaptionRenderTests: XCTestCase {
    func testWordCaptionChangesInsideTheSubtitleRegion() throws {
        let project = makeProject(wordByWord: true)
        let scene = project.scenes[0]
        let timeline = TimelineBuilder.build(scenes: [scene])
        let composer = FrameComposer(
            project: project,
            aspect: .landscape,
            timeline: timeline,
            size: Aspect.landscape.previewSize,
            useVideoFrames: false,
            language: .en,
            drawsSubtitles: true,
            counterIndex: 0,
            counterCount: 1
        )

        let first = try XCTUnwrap(composer.render(at: 0.15))
        let late = try XCTUnwrap(composer.render(at: 2.75))
        let changed = try changedPixels(first, late, verticalRange: 0.72...0.94)
        XCTAssertGreaterThan(changed, 200, "caption chunk did not change between 5% and 92% of the scene")
    }

    func testFullSentenceCaptionRegionIsStableWithoutWordMode() throws {
        let project = makeProject(wordByWord: false)
        let scene = project.scenes[0]
        let timeline = TimelineBuilder.build(scenes: [scene])
        let composer = FrameComposer(
            project: project,
            aspect: .landscape,
            timeline: timeline,
            size: Aspect.landscape.previewSize,
            useVideoFrames: false,
            language: .en,
            drawsSubtitles: true,
            counterIndex: 0,
            counterCount: 1
        )

        // Skip the entrance animation (0.18 s) so both frames show the caption
        // fully settled; this test is about the text staying constant.
        let first = try XCTUnwrap(composer.render(at: 0.5))
        let late = try XCTUnwrap(composer.render(at: 2.75))
        let changed = try changedPixels(first, late, verticalRange: 0.72...0.94)
        XCTAssertEqual(changed, 0, "without word mode the same caption must be drawn at both times")
    }

    func testCaptionFadesInOnSceneStart() throws {
        let project = makeProject(wordByWord: false)
        let scene = project.scenes[0]
        let timeline = TimelineBuilder.build(scenes: [scene])
        let composer = FrameComposer(
            project: project,
            aspect: .landscape,
            timeline: timeline,
            size: Aspect.landscape.previewSize,
            useVideoFrames: false,
            language: .en,
            drawsSubtitles: true,
            counterIndex: 0,
            counterCount: 1
        )
        let early = try XCTUnwrap(composer.render(at: 0.02))
        let settled = try XCTUnwrap(composer.render(at: 0.6))
        let changed = try changedPixels(early, settled, verticalRange: 0.72...0.94)
        XCTAssertGreaterThan(changed, 50, "caption should fade/rise in during the first 0.18 s")
    }

    // MARK: Fixture / pixels

    /// The scene counter is a per-frame label, not a constant. It regressed
    /// once when the composed text was cached without its index, which made
    /// every frame of an export read "01 / N".
    func testSceneCounterChangesBetweenScenes() throws {
        var first = Scene(kind: .feature, text: "Same line", keyword: nil, mediaID: nil, duration: 2)
        first.motion = .none
        first.transition = .cut
        var second = first
        second.id = UUID()
        let timeline = TimelineBuilder.build(scenes: [first, second])
        let composer = FrameComposer(
            project: Project(title: "Counter", products: [], scenes: [first, second]),
            aspect: .landscape,
            timeline: timeline,
            size: Aspect.landscape.previewSize,
            useVideoFrames: false,
            language: .en,
            drawsSubtitles: false
        )

        let firstFrame = try XCTUnwrap(composer.render(at: 0.5))
        let secondFrame = try XCTUnwrap(composer.render(at: 2.5))
        // The counter sits top-right, under the marketplace badge.
        let changed = try changedPixels(firstFrame, secondFrame, verticalRange: 0.06...0.10)
        XCTAssertGreaterThan(changed, 5, "counter must advance between scenes")
    }

    private func makeProject(wordByWord: Bool) -> Project {
        var scene = Scene(
            kind: .feature,
            text: "Alpha Bravo Charlie Delta",
            keyword: "Bravo",
            mediaID: nil,
            duration: 3
        )
        scene.motion = .none
        scene.transition = .cut
        var project = Project(title: "Word caption", products: [], scenes: [scene])
        project.subtitle.wordByWord = wordByWord
        project.subtitle.wordsPerCaption = 1
        return project
    }

    /// Counts pixels that differ by more than 8/255 inside a horizontal band.
    /// The counter is above the band and the progress bar below it, so only the
    /// subtitle can change.
    private func changedPixels(_ lhs: CGImage, _ rhs: CGImage, verticalRange: ClosedRange<Double>) throws -> Int {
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