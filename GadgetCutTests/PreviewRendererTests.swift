import AppKit
import XCTest
@testable import GadgetCut

/// Verifies the preview path actually decodes video frames (not thumbnails) and
/// honors `mediaStart`. Frames are written to /tmp for visual inspection.
@MainActor
final class PreviewRendererTests: XCTestCase {
    private var videoURL: URL!

    override func setUpWithError() throws {
        videoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCut-preview-\(UUID().uuidString).mp4")
        try TestVideoFactory.makeColorVideo(at: videoURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: videoURL)
    }

    func testPreviewDecodesTrimmedVideoFrames() throws {
        let project = makeProject(mediaStart: 2.0)
        let renderer = PreviewRenderer()
        let scene = project.scenes[0]

        let image = try XCTUnwrap(renderer.image(
            project: project,
            scene: scene,
            aspect: .landscape,
            language: .ko,
            sceneIndex: 0,
            sceneCount: 1,
            progress: 0.2
        ))
        save(image, name: "gadgetcut-preview-blue")
        XCTAssertGreaterThan(share(image) { $0.blueComponent > 0.5 && $0.blueComponent > $0.redComponent + 0.2 },
                             0.05, "trimmed frame should show the blue third of the source")
    }

    func testTrimStartChangesPreviewFrame() throws {
        let trimmed = makeProject(mediaStart: 2.0)
        let original = makeProject(mediaStart: 0)
        let renderer = PreviewRenderer()

        let blue = try XCTUnwrap(renderer.image(
            project: trimmed, scene: trimmed.scenes[0], aspect: .landscape,
            language: .ko, sceneIndex: 0, sceneCount: 1, progress: 0.1
        ))
        let red = try XCTUnwrap(renderer.image(
            project: original, scene: original.scenes[0], aspect: .landscape,
            language: .ko, sceneIndex: 0, sceneCount: 1, progress: 0.1
        ))
        save(red, name: "gadgetcut-preview-red")

        XCTAssertGreaterThan(share(blue) { $0.blueComponent > 0.5 && $0.blueComponent > $0.redComponent + 0.2 }, 0.05)
        XCTAssertGreaterThan(share(red) { $0.redComponent > 0.5 && $0.redComponent > $0.blueComponent + 0.2 }, 0.05)
    }

    /// 540p preview must sustain playback; this is a floor, not a benchmark.
    func testPreviewFrameBudget() throws {
        let project = makeProject(mediaStart: 0)
        let renderer = PreviewRenderer()
        let started = Date()
        for frame in 0..<60 {
            _ = renderer.image(
                project: project, scene: project.scenes[0], aspect: .landscape,
                language: .ko, sceneIndex: 0, sceneCount: 1,
                progress: Double(frame) / 60.0
            )
        }
        let elapsed = Date().timeIntervalSince(started)
        print(String(format: "PREVIEW_FPS=%.1f (60 frames in %.2fs)", 60 / max(elapsed, 0.001), elapsed))
        XCTAssertLessThan(elapsed, 4.0, "preview fell below 15fps")
    }

    // MARK: Helpers

    private func makeProject(mediaStart: Double) -> Project {
        var asset = MediaAsset(localPath: videoURL.path, kind: .video)
        asset.status = .ready
        asset.pixelWidth = 320
        asset.pixelHeight = 180
        asset.duration = 3
        asset.fileName = "color.mp4"

        let product = Product(source: SampleLibrary.payload, media: [asset])
        var scene = Scene(kind: .feature, text: "140W charging station", duration: 3)
        scene.mediaID = asset.id
        scene.mediaStart = mediaStart
        return Project(title: "Preview test", products: [product], scenes: [scene])
    }

    private func share(_ image: NSImage, where predicate: (NSColor) -> Bool) -> Double {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 0 }
        let rep = NSBitmapImageRep(cgImage: cg)
        var hits = 0
        var total = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 4) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                total += 1
                if predicate(color) { hits += 1 }
            }
        }
        return total == 0 ? 0 : Double(hits) / Double(total)
    }

    private func save(_ image: NSImage, name: String) {
        guard let data = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: data),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
        try? png.write(to: url)
        print("PREVIEW_SAMPLE=\(url.path)")
    }
}
