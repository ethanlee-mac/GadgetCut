import AppKit
import AVFoundation
import CoreImage
import XCTest
@testable import GadgetCut

/// Exercises the video reader used by preview and export: forward playback,
/// backward scrubbing (which must restart the reader) and a non-zero trim start.
final class VideoSourceTests: XCTestCase {
    private var videoURL: URL!

    override func setUpWithError() throws {
        videoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCut-trim-\(UUID().uuidString).mp4")
        try TestVideoFactory.makeColorVideo(at: videoURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: videoURL)
    }

    func testForwardPlaybackThenBackwardSeek() throws {
        let source = try XCTUnwrap(VideoSource(path: videoURL.path, start: 0, ciContext: CIContext()))
        assertColor(try XCTUnwrap(source.image(at: 2.2)), red: 0, green: 0, blue: 1)
        // Backward scrub must restart instead of returning the last decoded frame.
        assertColor(try XCTUnwrap(source.image(at: 0.2)), red: 1, green: 0, blue: 0)
        assertColor(try XCTUnwrap(source.image(at: 1.2)), red: 0, green: 1, blue: 0)
    }

    func testTrimStartOffsetsSource() throws {
        let source = try XCTUnwrap(VideoSource(path: videoURL.path, start: 2.0, ciContext: CIContext()))
        assertColor(try XCTUnwrap(source.image(at: 0.2)), red: 0, green: 0, blue: 1)
        assertColor(try XCTUnwrap(source.image(at: 0.8)), red: 0, green: 0, blue: 1)
    }

    // MARK: Helpers

    private func assertColor(_ image: NSImage, red: CGFloat, green: CGFloat, blue: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let color = NSBitmapImageRep(cgImage: cg)
                .colorAt(x: cg.width / 2, y: cg.height / 2)?
                .usingColorSpace(.sRGB) else {
            return XCTFail("could not sample video frame", file: file, line: line)
        }
        XCTAssertEqual(color.redComponent, red, accuracy: 0.3, file: file, line: line)
        XCTAssertEqual(color.greenComponent, green, accuracy: 0.3, file: file, line: line)
        XCTAssertEqual(color.blueComponent, blue, accuracy: 0.3, file: file, line: line)
    }
}
