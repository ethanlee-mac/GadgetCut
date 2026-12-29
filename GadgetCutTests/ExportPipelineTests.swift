import AppKit
import AVFoundation
import XCTest
@testable import GadgetCut

final class ExportAspectChoiceTests: XCTestCase {
    func testCurrentFollowsPreviewAspect() {
        XCTAssertEqual(ExportAspectChoice.current.aspects(current: .landscape), [.landscape])
        XCTAssertEqual(ExportAspectChoice.current.aspects(current: .portrait), [.portrait])
    }

    func testExplicitChoices() {
        XCTAssertEqual(ExportAspectChoice.landscape.aspects(current: .portrait), [.landscape])
        XCTAssertEqual(ExportAspectChoice.portrait.aspects(current: .landscape), [.portrait])
        XCTAssertEqual(ExportAspectChoice.both.aspects(current: .portrait), [.landscape, .portrait])
    }
}

/// End-to-end export smoke test: one product scene plus intro/outro cards,
/// rendered to both aspect ratios through the real TTS → mix → frames → mux path.
/// The local Qwen model is not required; the macOS `say` fallback is accepted.
final class ExportPipelineTests: XCTestCase {
    private final class MessageLog: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []

        func append(_ message: String) {
            lock.lock()
            items.append(message)
            lock.unlock()
        }

        var snapshot: [String] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    func testExportProducesBothAspectRatios() async throws {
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
        let scene = Scene(
            productID: product.id,
            kind: .hook,
            text: "이게 46달러라고? 140와트 충전 스테이션이에요.",
            keyword: "46달러",
            mediaID: hero.id,
            duration: 2.2
        )
        var project = Project(title: "ASOMETECH 140W", products: [product], scenes: [scene])

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutExportTests", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        print("SMOKE_OUTPUT=\(folder.path)")

        var settings = AppSettings()
        settings.outputFolder = folder.path
        settings.useIntroOutro = true
        settings.ttsFallbackEnabled = true
        // Force the fallback path: the app-owned venv does not exist in tests.
        settings.ttsVenvPath = folder.appendingPathComponent("missing-venv").path
        project.outputFolder = folder.path

        let exporter = ExportService()
        let messages = MessageLog()
        let result = try await exporter.export(
            project: project,
            settings: settings,
            language: .ko
        ) { _, message in
            messages.append(message)
        }

        XCTAssertEqual(result.urls.count, 2)
        XCTAssertEqual(Set(result.urls.map(\.lastPathComponent)).count, 2)
        XCTAssertGreaterThan(result.totalDuration, 5.0)
        XCTAssertTrue(result.usedFallbackVoice, "tests should exercise the say fallback")
        XCTAssertFalse(messages.snapshot.isEmpty)

        for url in result.urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            XCTAssertGreaterThan(duration.seconds, 5.0)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(videoTracks.count, 1, "video track missing in \(url.lastPathComponent)")
            XCTAssertEqual(audioTracks.count, 1, "audio track missing in \(url.lastPathComponent)")

            let size = try await videoTracks[0].load(.naturalSize)
            let portrait = url.lastPathComponent.contains(Aspect.portrait.rawValue)
            let expected = portrait ? Aspect.portrait.pixelSize : Aspect.landscape.pixelSize
            XCTAssertEqual(abs(size.width), expected.width, accuracy: 1)
            XCTAssertEqual(abs(size.height), expected.height, accuracy: 1)
        }
    }

    func testSingleAspectExportRendersOnlyRequestedRatio() async throws {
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
        let scene = Scene(
            productID: product.id,
            kind: .hook,
            text: "세로 영상만 빠르게 내보내는 테스트입니다.",
            keyword: "세로",
            mediaID: hero.id,
            duration: 1.2
        )
        var project = Project(title: "Single aspect", products: [product], scenes: [scene])

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutSingleAspectTests", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var settings = AppSettings()
        settings.outputFolder = folder.path
        settings.useIntroOutro = false
        settings.ttsFallbackEnabled = true
        settings.ttsVenvPath = folder.appendingPathComponent("missing-venv").path
        project.outputFolder = folder.path

        let exporter = ExportService()
        let messages = MessageLog()
        let result = try await exporter.export(
            project: project,
            settings: settings,
            language: .ko,
            aspects: [.portrait]
        ) { _, message in
            messages.append(message)
        }

        XCTAssertEqual(result.urls.count, 1, "only the requested aspect should be rendered")
        let output = try XCTUnwrap(result.urls.first)
        XCTAssertTrue(output.lastPathComponent.contains(Aspect.portrait.rawValue))
        XCTAssertFalse(output.lastPathComponent.contains(Aspect.landscape.rawValue))
        XCTAssertTrue(messages.snapshot.contains("export.stage.frames.916.single"))

        let asset = AVURLAsset(url: output)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1)
        let size = try await videoTracks[0].load(.naturalSize)
        XCTAssertEqual(abs(size.width), Aspect.portrait.pixelSize.width, accuracy: 1)
        XCTAssertEqual(abs(size.height), Aspect.portrait.pixelSize.height, accuracy: 1)

        XCTAssertEqual(result.sidecars.count, 3, "SRT + description + portrait thumbnail")
        let srtURL = try XCTUnwrap(result.sidecars.first { $0.pathExtension == "srt" })
        let srt = try String(contentsOf: srtURL, encoding: .utf8)
        XCTAssertTrue(srt.hasPrefix("1\n00:00:00,000 --> 00:00:01,200\n세로 영상만 빠르게 내보내는 테스트입니다."))

        // The video, SRT, description and thumbnail of one run must share the
        // same `{slug}-{timestamp}` base; a render that crosses a minute used
        // to give the sidecars a different stamp from the MP4.
        let videoBase = output.deletingPathExtension().lastPathComponent
        let expectedBase = String(videoBase.dropLast(Aspect.portrait.rawValue.count + 1))
        XCTAssertEqual(srtURL.deletingPathExtension().lastPathComponent, expectedBase)

        let descriptionURL = try XCTUnwrap(result.sidecars.first { $0.pathExtension == "txt" })
        XCTAssertEqual(descriptionURL.deletingPathExtension().lastPathComponent, "\(expectedBase)-youtube")
        let description = try String(contentsOf: descriptionURL, encoding: .utf8)
        XCTAssertTrue(description.hasPrefix("Single aspect"))
        XCTAssertTrue(description.contains("가격: USD 46.10"))
        XCTAssertTrue(description.contains("판매처: ALIEXPRESS"))
        XCTAssertTrue(description.contains("https://www.aliexpress.com/item/1005006842.html"))

        let thumbnailURL = try XCTUnwrap(result.sidecars.first { $0.pathExtension == "png" })
        XCTAssertTrue(thumbnailURL.lastPathComponent.contains("thumb-\(Aspect.portrait.rawValue)"))
        XCTAssertEqual(thumbnailURL.deletingPathExtension().lastPathComponent,
                       "\(expectedBase)-thumb-\(Aspect.portrait.rawValue)")
        let thumbnail = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: thumbnailURL)))
        XCTAssertEqual(thumbnail.pixelsWide, Int(Aspect.portrait.pixelSize.width))
        XCTAssertEqual(thumbnail.pixelsHigh, Int(Aspect.portrait.pixelSize.height))

        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(files.contains { $0.contains(Aspect.landscape.rawValue) })
    }

    /// Cancelling between aspects must not leave the first aspect's MP4 or
    /// sidecars behind in the user's output folder.
    func testCancelledExportRemovesPartialOutputs() async throws {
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
        let scene = Scene(
            productID: product.id,
            kind: .hook,
            text: "취소 테스트입니다.",
            keyword: "취소",
            mediaID: hero.id,
            duration: 1.0
        )
        var project = Project(title: "Cancel cleanup", products: [product], scenes: [scene])

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutCancelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var settings = AppSettings()
        settings.outputFolder = folder.path
        settings.useIntroOutro = false
        settings.ttsFallbackEnabled = true
        settings.ttsVenvPath = folder.appendingPathComponent("missing-venv").path
        settings.exportSRT = true
        settings.exportDescription = true
        settings.exportThumbnail = true
        project.outputFolder = folder.path

        let box = CancelBox()
        let exporter = ExportService()
        let task = Task {
            try await exporter.export(
                project: project,
                settings: settings,
                language: .ko,
                aspects: [.landscape, .portrait]
            ) { _, message in
                if message == "export.stage.mux" {
                    box.cancel()
                }
            }
        }
        box.set { task.cancel() }

        do {
            _ = try await task.value
            XCTFail("cancelled export should throw")
        } catch {
            // CancellationError or an AppError wrapping cancellation.
        }

        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(leftovers.isEmpty, "failed export left files behind: \(leftovers)")
    }
}

/// Cancelling at each export stage must throw and leave the output folder
/// exactly as it was: no MP4, sidecar, or half-written temp file.
final class ExportCancellationStageTests: XCTestCase {
    func testCancelAtEachStageLeavesNoOutputs() async throws {
        let stages = [
            "export.stage.voice",
            "export.stage.frames.169.single",
            "export.stage.mux",
            "export.stage.sidecars"
        ]
        for stage in stages {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("GadgetCutCancelStage-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }

            var project = Project(
                title: "Cancel \(stage)",
                products: [],
                scenes: [Scene(kind: .hook, text: "취소 시점 테스트입니다.", keyword: "취소", duration: 0.8)]
            )
            project.outputFolder = folder.path

            var settings = AppSettings()
            settings.outputFolder = folder.path
            settings.useIntroOutro = false
            settings.ttsFallbackEnabled = true
            settings.ttsVenvPath = folder.appendingPathComponent("missing-venv").path
            settings.exportSRT = true
            settings.exportDescription = true
            settings.exportThumbnail = true

            let box = CancelBox()
            let exporter = ExportService()
            let task = Task {
                try await exporter.export(
                    project: project,
                    settings: settings,
                    language: .ko,
                    aspects: [.landscape]
                ) { _, message in
                    if message == stage { box.cancel() }
                }
            }
            box.set { task.cancel() }

            do {
                _ = try await task.value
                XCTFail("\(stage): cancelled export should throw")
            } catch {
                // CancellationError or an AppError wrapping cancellation.
            }

            let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            XCTAssertTrue(leftovers.isEmpty, "\(stage): failed export left files behind: \(leftovers)")
        }
    }
}

final class ExportDiskSpaceTests: XCTestCase {
    func testRequirementScalesWithDurationAndAspects() {
        let one = ExportService.diskRequirement(duration: 30, aspects: [.landscape])
        let two = ExportService.diskRequirement(duration: 30, aspects: [.landscape, .portrait])
        let longer = ExportService.diskRequirement(duration: 60, aspects: [.landscape])
        XCTAssertGreaterThan(two.outputBytes, one.outputBytes)
        XCTAssertGreaterThan(longer.tempBytes, one.tempBytes)
        XCTAssertEqual(two.totalBytes, two.tempBytes + two.outputBytes)
        XCTAssertGreaterThan(one.outputBytes, 50 * 1024 * 1024)
    }

    func testExportFailsFastWhenDiskSpaceIsInsufficient() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutDiskSpaceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var project = Project(
            title: "Disk",
            products: [],
            scenes: [Scene(kind: .hook, text: "disk space", duration: 2)]
        )
        project.outputFolder = folder.path
        var settings = AppSettings()
        settings.outputFolder = folder.path
        settings.ttsFallbackEnabled = true
        let exporter = ExportService(availableCapacity: { _ in 1024 })
        do {
            _ = try await exporter.export(project: project, settings: settings, language: .ko) { _, _ in }
            XCTFail("export should fail before rendering when disk space is insufficient")
        } catch let error as AppError {
            XCTAssertEqual(error.messageKey, "error.render.diskSpace")
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(leftovers.isEmpty, "preflight failure must not leave outputs: \(leftovers)")
    }
}

final class LoudnessTests: XCTestCase {
    func testNormalizeAppliesGainInPlaceAndStaysUnderCeiling() throws {
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        ))
        let frames = 48_000
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for index in 0..<frames {
            let sample = Float(sin(2 * Double.pi * 440 * Double(index) / 48_000)) * 0.05
            channels[0][index] = sample
            channels[1][index] = sample
        }

        Loudness.normalize(buffer: buffer, targetLUFS: -14, ceilingDBTP: -1.5)

        var peak: Float = 0
        for index in 0..<frames {
            peak = max(peak, abs(channels[0][index]))
        }
        XCTAssertGreaterThan(peak, 0.05, "quiet audio should be raised toward the target")
        let ceiling = Float(pow(10, -1.5 / 20))
        XCTAssertLessThanOrEqual(peak, ceiling + 0.001)
    }
}

/// Regression for the narration-tail click: a single `AVAudioFile.read(into:)`
/// returns only whole 1024-frame packets, dropping the final partial block.
final class ExportAudioReadTests: XCTestCase {
    func testReadAudioBufferKeepsPartialFinalBlock() throws {
        let frames = 5_000 // 4 × 1024 + 904: one short final packet.
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 1,
            interleaved: false
        ))
        let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        source.frameLength = AVAudioFrameCount(frames)
        let samples = try XCTUnwrap(source.floatChannelData?[0])
        for index in 0..<frames {
            samples[index] = Float(index) / Float(frames)
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-audio-read-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let file = try AVAudioFile(
                forWriting: url,
                settings: format.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            try file.write(from: source)
        }

        let result = try XCTUnwrap(ExportService().readAudioBuffer(url))
        XCTAssertEqual(result.count, frames)
        XCTAssertEqual(Int(result.buffer.frameLength), frames)
        let read = try XCTUnwrap(result.buffer.floatChannelData?[0])
        XCTAssertEqual(read[frames - 1], samples[frames - 1], accuracy: 1e-6)
    }
}
