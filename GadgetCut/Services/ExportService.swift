import AppKit
import AVFoundation
import Foundation

// MARK: - ExportService

/// Renders a project to MP4 for each requested aspect.
///
/// Order: voice synthesis (cached per sentence) → audio mix + loudness →
/// deterministic frames → MP4 mux. Preview and export share `FrameComposer`
/// and `SubtitleRenderer`; the only difference is canvas size and video frames.
final class ExportService {
    struct Result {
        let urls: [URL]
        let sidecars: [URL]
        let sceneDurations: [UUID: Double]
        let usedFallbackVoice: Bool
        let totalDuration: Double
    }

    struct PreparedScene {
        let scene: Scene
        let audioURL: URL?
        let audioDuration: Double
        let duration: Double
    }

    private let tts: TTSService
    private let fileManager = FileManager.default
    /// When the voice service is shared with the rest of the app, the export
    /// must not stop the warm model.
    private let shutsDownTTS: Bool
    private let availableCapacity: (URL) -> Int64?

    init(
        tts: TTSService = TTSService(),
        shutsDownTTS: Bool = true,
        availableCapacity: ((URL) -> Int64?)? = nil
    ) {
        self.tts = tts
        self.shutsDownTTS = shutsDownTTS
        self.availableCapacity = availableCapacity ?? Self.defaultAvailableCapacity
    }

    // MARK: Entry point

    func export(
        project: Project,
        settings: AppSettings,
        language: AppLanguage,
        aspects: [Aspect] = Aspect.allCases,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Result {
        do {
            let result = try await runExport(
                project: project,
                settings: settings,
                language: language,
                aspects: aspects,
                progress: progress
            )
            if shutsDownTTS { await tts.shutdown() }
            return result
        } catch {
            // A failed or cancelled export must not leave the owned Python
            // daemon holding GPU/model memory after the job is gone.
            if shutsDownTTS { await tts.shutdown() }
            throw error
        }
    }

    private func runExport(
        project: Project,
        settings: AppSettings,
        language: AppLanguage,
        aspects: [Aspect],
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Result {
        guard !project.scenes.isEmpty else {
            throw AppError(.render, 2, messageKey: "error.render.export", detail: "no scenes")
        }
        guard !aspects.isEmpty else {
            throw AppError(.render, 2, messageKey: "error.render.export", detail: "no aspects")
        }
        let outputFolder = URL(fileURLWithPath: settings.outputFolder.isEmpty ? project.outputFolder : settings.outputFolder)
        do {
            try fileManager.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        } catch {
            throw AppError(.perm, 1, messageKey: "error.perm.access", detail: outputFolder.path)
        }
        try checkDiskSpace(outputFolder: outputFolder, project: project, aspects: aspects)

        // 1-3. Voice, timeline and audio mix for each distinct ratio content.
        // A fresh project has the same film in both ratios, so it is prepared
        // once and reused. Once a ratio diverges, each ratio gets its own
        // narration, timeline and mix.
        let resolved: [(aspect: Aspect, project: Project)] = aspects.map {
            ($0, project.resolved(for: $0))
        }
        let sharedContent = resolved.dropFirst().allSatisfy {
            $0.project.liveContent == resolved[0].project.liveContent
        }

        var preparations: [Aspect: Preparation] = [:]
        var audioURLs: [URL] = []
        var fallbackUsed = false
        if sharedContent {
            let preparation = try await prepare(
                project: resolved[0].project,
                settings: settings,
                language: language,
                range: 0.02...0.45,
                progress: progress
            )
            for entry in resolved {
                preparations[entry.aspect] = preparation
            }
            audioURLs.append(preparation.audioURL)
            fallbackUsed = preparation.fallbackUsed
        } else {
            for (index, entry) in resolved.enumerated() {
                try Task.checkCancellation()
                let lower = 0.02 + 0.43 * (Double(index) / Double(resolved.count))
                let upper = 0.02 + 0.43 * (Double(index + 1) / Double(resolved.count))
                let preparation = try await prepare(
                    project: entry.project,
                    settings: settings,
                    language: language,
                    range: lower...upper,
                    progress: progress
                )
                preparations[entry.aspect] = preparation
                audioURLs.append(preparation.audioURL)
                fallbackUsed = fallbackUsed || preparation.fallbackUsed
            }
        }
        defer {
            for url in audioURLs { try? fileManager.removeItem(at: url) }
        }

        // 4. Frames + mux for each requested aspect
        var outputs: [URL] = []
        var sidecars: [URL] = []
        var succeeded = false
        defer {
            // If a later aspect or sidecar fails, do not leave earlier outputs
            // from this failed run behind in the user's output folder.
            if !succeeded {
                for url in outputs + sidecars {
                    try? fileManager.removeItem(at: url)
                }
            }
        }
        // One base for the whole run, so the MP4s, SRT, description and
        // thumbnails share a timestamp even when the render crosses a minute.
        // Variant batches add their label so H1C2 does not overwrite H1C1.
        let runTitle = project.exportLabel.map { "\(project.title) \($0)" } ?? project.title
        let runBase = uniqueRunBase(folder: outputFolder, title: runTitle)
        let framesBase = 0.45
        let framesSpan = 0.48
        for (aspectIndex, aspect) in aspects.enumerated() {
            try Task.checkCancellation()
            let base = framesBase + framesSpan * (Double(aspectIndex) / Double(aspects.count))
            let span = framesSpan / Double(aspects.count)
            let frameKey: String
            if aspects.count == 1 {
                frameKey = aspect == .landscape
                    ? "export.stage.frames.169.single"
                    : "export.stage.frames.916.single"
            } else {
                frameKey = aspect == .landscape
                    ? "export.stage.frames.169"
                    : "export.stage.frames.916"
            }
            guard let preparation = preparations[aspect] else { continue }
            let aspectProject = resolved.first(where: { $0.aspect == aspect })?.project ?? project
            let videoURL = try renderVideo(
                project: aspectProject,
                aspect: aspect,
                timeline: preparation.timeline,
                language: language,
                channelName: settings.channelName,
                progress: { fraction, message in
                    let key = message == "export.stage.frames" ? frameKey : message
                    progress(base + span * fraction * 0.86, key)
                }
            )
            defer { try? fileManager.removeItem(at: videoURL) }
            progress(base + span * 0.90, "export.stage.mux")
            let outputURL = uniqueOutputURL(folder: outputFolder, runBase: runBase, aspect: aspect)
            try await mux(videoURL: videoURL, audioURL: preparation.audioURL, to: outputURL)
            outputs.append(outputURL)
            DebugLogger.shared.perf("Export", "\(aspect.label) → \(outputURL.lastPathComponent)")
        }

        // 5. Sidecars: SRT, description, per-aspect thumbnail
        let sidecarEntry = resolved[0]
        guard let sidecarPreparation = preparations[sidecarEntry.aspect] else {
            throw AppError(.render, 2, messageKey: "error.render.export", detail: "no preparation")
        }
        let sidecarTimeline = sidecarPreparation.timeline
        var sceneDurations: [UUID: Double] = [:]
        for preparation in preparations.values {
            sceneDurations.merge(preparation.sceneDurations) { first, _ in first }
        }
        let wantsSidecars = settings.exportSRT || settings.exportDescription || settings.exportThumbnail
        if wantsSidecars {
            try Task.checkCancellation()
            progress(0.94, "export.stage.sidecars")
            try Task.checkCancellation()
            var step = 0
            let designCount = project.thumbnailDesigns?.count ?? 0
            let thumbnailSteps = designCount > 0 ? designCount : aspects.count
            let totalSteps = (settings.exportSRT ? 1 : 0)
                + (settings.exportDescription ? 1 : 0)
                + (settings.exportThumbnail ? thumbnailSteps : 0)
            func nextProgress() {
                step += 1
                progress(0.94 + 0.05 * (Double(step) / Double(max(totalSteps, 1))), "export.stage.sidecars")
            }

            if settings.exportSRT {
                try Task.checkCancellation()
                let url = outputFolder.appendingPathComponent("\(runBase).srt")
                try ExportExtras.srt(timeline: sidecarTimeline).write(to: url, atomically: true, encoding: .utf8)
                sidecars.append(url)
                DebugLogger.shared.info("Export", "SRT → \(url.lastPathComponent)")
                nextProgress()
            }
            if settings.exportDescription {
                try Task.checkCancellation()
                let url = outputFolder.appendingPathComponent("\(runBase)-youtube.txt")
                try ExportExtras.description(
                    project: sidecarEntry.project,
                    timeline: sidecarTimeline,
                    language: language,
                    channelName: settings.channelName
                )
                .write(to: url, atomically: true, encoding: .utf8)
                sidecars.append(url)
                DebugLogger.shared.info("Export", "YouTube description → \(url.lastPathComponent)")
                nextProgress()
            }
            if settings.exportThumbnail {
                let designs = project.thumbnailDesigns ?? []
                if designs.isEmpty {
                    for aspect in aspects {
                        try Task.checkCancellation()
                        let url = outputFolder.appendingPathComponent("\(runBase)-thumb-\(aspect.rawValue).png")
                        let thumbnailProject = resolved.first(where: { $0.aspect == aspect })?.project ?? project
                        try writeThumbnail(
                            project: thumbnailProject,
                            aspect: aspect,
                            timeline: preparations[aspect]?.timeline ?? sidecarTimeline,
                            language: language,
                            channelName: settings.channelName,
                            to: url
                        )
                        sidecars.append(url)
                        DebugLogger.shared.info("Export", "thumbnail \(aspect.label) → \(url.lastPathComponent)")
                        nextProgress()
                    }
                } else {
                    // Studio designs are fixed 1080×1920 posters, so they are
                    // written once per variant instead of once per aspect.
                    for (index, design) in designs.enumerated() {
                        try Task.checkCancellation()
                        let url = outputFolder.appendingPathComponent("\(runBase)-thumb-\(index + 1).png")
                        try writeDesignThumbnail(design: design, to: url)
                        sidecars.append(url)
                        DebugLogger.shared.info("Export", "thumbnail v\(index + 1) → \(url.lastPathComponent)")
                        nextProgress()
                    }
                }
            }
        }

        try Task.checkCancellation()
        progress(1.0, "export.stage.done")
        succeeded = true
        return Result(
            urls: outputs,
            sidecars: sidecars,
            sceneDurations: sceneDurations,
            usedFallbackVoice: fallbackUsed,
            totalDuration: sidecarTimeline.totalDuration
        )
    }

    // MARK: Disk space preflight

    struct DiskRequirement: Equatable {
        let tempBytes: Int64
        let outputBytes: Int64
        var totalBytes: Int64 { tempBytes + outputBytes }
    }

    /// Planned scene lengths plus card padding are a safe upper bound because
    /// TTS-driven timing clamps each scene near its stored duration.
    static func estimatedDuration(for project: Project) -> Double {
        let planned = project.scenes.reduce(0.0) { $0 + max($1.duration, 0.5) }
        return max(planned, 1.0) * 1.25 + 10
    }

    /// 14 Mbps H.264 temp render + passthrough output copy, 48 kHz stereo
    /// float32 WAV mix, and 50 MB headroom for sidecars/thumbnails/container
    /// overhead. Temp and output estimates stay separate so two volumes are
    /// each checked for what actually lands there.
    static func diskRequirement(duration: Double, aspects: [Aspect]) -> DiskRequirement {
        let seconds = max(duration, 1)
        let count = Double(max(aspects.count, 1))
        let videoBytes = Int64(seconds * 1_750_000 * count)
        let audioBytes = Int64(seconds * 384_000)
        let margin: Int64 = 50 * 1024 * 1024
        return DiskRequirement(
            tempBytes: videoBytes + audioBytes + margin,
            outputBytes: videoBytes + margin
        )
    }

    private static func defaultAvailableCapacity(for url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage {
            return important
        }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    private static func sameVolume(_ first: URL, _ second: URL) -> Bool {
        guard let left = try? first.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject,
              let right = try? second.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject else {
            return true
        }
        return left.isEqual(right)
    }

    private func checkDiskSpace(outputFolder: URL, project: Project, aspects: [Aspect]) throws {
        let duration = Self.estimatedDuration(for: project)
        let requirement = Self.diskRequirement(duration: duration, aspects: aspects)
        let temporaryFolder = fileManager.temporaryDirectory
        if Self.sameVolume(outputFolder, temporaryFolder) {
            if let available = availableCapacity(outputFolder), available < requirement.totalBytes {
                throw diskSpaceError(required: requirement.totalBytes, available: available, path: outputFolder.path)
            }
        } else {
            if let available = availableCapacity(outputFolder), available < requirement.outputBytes {
                throw diskSpaceError(required: requirement.outputBytes, available: available, path: outputFolder.path)
            }
            if let available = availableCapacity(temporaryFolder), available < requirement.tempBytes {
                throw diskSpaceError(required: requirement.tempBytes, available: available, path: temporaryFolder.path)
            }
        }
    }

    private func diskSpaceError(required: Int64, available: Int64, path: String) -> AppError {
        AppError(
            .render,
            3,
            messageKey: "error.render.diskSpace",
            detail: "need \(required) bytes, available \(available) bytes at \(path)"
        )
    }

    // MARK: Preparation

    /// Everything one ratio needs before frames can be rendered. Shared by both
    /// ratios when their content is still identical.
    private struct Preparation {
        let timeline: Timeline
        let audioURL: URL
        let sceneDurations: [UUID: Double]
        let fallbackUsed: Bool
    }

    /// Voice synthesis, timeline assembly and audio mix for one ratio.
    /// `range` maps this work onto the export's overall progress bar.
    private func prepare(
        project: Project,
        settings: AppSettings,
        language: AppLanguage,
        range: ClosedRange<Double>,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> Preparation {
        func report(_ fraction: Double, _ key: String) {
            progress(range.lowerBound + (range.upperBound - range.lowerBound) * fraction, key)
        }

        // 1. Voice
        report(0, "export.stage.voice")
        let voiceConfig = TTSService.configuration(
            settings: settings,
            language: language,
            voiceLanguageOverride: project.dubbingLanguage,
            voiceProfileID: project.voiceProfileID
        )
        var prepared: [PreparedScene] = []
        var fallbackUsed = false
        let realCount = max(project.scenes.count, 1)
        for (index, scene) in project.scenes.enumerated() {
            try Task.checkCancellation()
            let fraction = 0.65 * (Double(index) / Double(realCount))
            report(fraction, "export.stage.voice")
            let text = scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                prepared.append(PreparedScene(scene: scene, audioURL: nil, audioDuration: 0, duration: max(scene.duration, 1.0)))
                continue
            }
            do {
                let audio = try await tts.synthesize(text: text, configuration: voiceConfig)
                if audio.usedFallback { fallbackUsed = true }
                let duration = SceneTiming.narration(audioDuration: audio.duration)
                prepared.append(PreparedScene(scene: scene, audioURL: audio.url, audioDuration: audio.duration, duration: duration))
            } catch {
                DebugLogger.shared.warn("Export", "voice failed for scene \(index + 1): \(error.localizedDescription)")
                if settings.ttsFallbackEnabled {
                    let duration = SceneTiming.fallback(estimated: scene.estimatedDuration)
                    prepared.append(PreparedScene(scene: scene, audioURL: nil, audioDuration: 0, duration: duration))
                    fallbackUsed = true
                } else {
                    throw error
                }
            }
            try Task.checkCancellation()
        }

        // 2. Timeline (intro / outro cards are part of the exported film)
        let includeCards = settings.useIntroOutro
        let timelineScenes = makeTimelineScenes(project: project, prepared: prepared, includeCards: includeCards, language: language)
        var timeline = TimelineBuilder.build(scenes: timelineScenes)
        // Beat snap is opt-in. It slides each cut to the nearest BGM onset but
        // stops at the narration length, so the last syllable is never clipped.
        if let sfx = project.sfx, sfx.beatSnap,
           let bgmPath = resolvedBGMPath(project: project, settings: settings) {
            let onsets = BeatAnalyzer.onsets(in: URL(fileURLWithPath: bgmPath))
            if !onsets.isEmpty {
                let minimumByScene = Dictionary(uniqueKeysWithValues: prepared.map {
                    ($0.scene.id, max(0.6, $0.audioDuration + 0.18))
                })
                let minimums = timelineScenes.map { scene -> Double in
                    if scene.kind == .intro || scene.kind == .outro { return 0.8 }
                    return minimumByScene[scene.id] ?? max(0.6, scene.duration * 0.6)
                }
                let originalDurations = timelineScenes.map(\.duration)
                let snapped = BeatAnalyzer.snap(
                    durations: originalDurations,
                    minimums: minimums,
                    onsets: onsets
                )
                if snapped != originalDurations {
                    var adjusted = timelineScenes
                    for index in adjusted.indices {
                        adjusted[index].duration = snapped[index]
                    }
                    timeline = TimelineBuilder.build(scenes: adjusted)
                    DebugLogger.shared.info("Export", "Beat snap · \(onsets.count) onsets · \(adjusted.count) scenes")
                }
            }
        }
        var sceneDurations: [UUID: Double] = [:]
        for timed in timeline.scenes where timed.scene.kind != .intro && timed.scene.kind != .outro {
            sceneDurations[timed.scene.id] = timed.duration
        }

        // 3. Audio mix
        report(0.767, "export.stage.mix")
        let audioURL = try mixAudio(
            project: project,
            settings: settings,
            timeline: timeline,
            prepared: prepared
        )
        report(1, "export.stage.audioReady")
        return Preparation(
            timeline: timeline,
            audioURL: audioURL,
            sceneDurations: sceneDurations,
            fallbackUsed: fallbackUsed
        )
    }

    private func makeTimelineScenes(
        project: Project,
        prepared: [PreparedScene],
        includeCards: Bool,
        language: AppLanguage
    ) -> [Scene] {
        let durations = Dictionary(uniqueKeysWithValues: prepared.map { ($0.scene.id, $0.duration) })
        return FilmTimeline.makeScenes(
            project: project,
            durations: durations,
            includeCards: includeCards,
            language: language
        )
    }

    // MARK: Video

    private func renderVideo(
        project: Project,
        aspect: Aspect,
        timeline: Timeline,
        language: AppLanguage,
        channelName: String,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws -> URL {
        let size = aspect.pixelSize
        let fps = 30
        let frameCount = max(1, Int(ceil(timeline.totalDuration * Double(fps))))
        let url = fileManager.temporaryDirectory
            .appendingPathComponent("GadgetCut-\(aspect.rawValue)-\(UUID().uuidString).mp4")
        try? fileManager.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        var completed = false
        defer {
            if !completed {
                // Cancellation or a writer error must not leave a half-written
                // temp MP4 behind.
                writer.cancelWriting()
                try? fileManager.removeItem(at: url)
            }
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 14_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
                AVVideoAllowFrameReorderingKey: true
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "video input rejected")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: writer.error?.localizedDescription ?? "startWriting")
        }
        writer.startSession(atSourceTime: .zero)

        let composer = FrameComposer(
            project: project,
            aspect: aspect,
            timeline: timeline,
            size: size,
            useVideoFrames: true,
            language: language,
            channelName: channelName
        )
        let started = Date()
        for frame in 0..<frameCount {
            if frame % 15 == 0 {
                try Task.checkCancellation()
            }
            // A failed or cancelled writer never becomes ready again, and the
            // old unbounded wait turned that into a permanent hang that also
            // ignored the Cancel button.
            let readyDeadline = Date().addingTimeInterval(30)
            while !input.isReadyForMoreMediaData {
                if writer.status != .writing {
                    throw AppError(
                        .render, 1,
                        messageKey: "error.render.export",
                        detail: writer.error?.localizedDescription ?? "writer \(writer.status.rawValue)"
                    )
                }
                try Task.checkCancellation()
                guard Date() < readyDeadline else {
                    throw AppError(.render, 1, messageKey: "error.render.export", detail: "video input stalled at frame \(frame)")
                }
                usleep(400)
            }
            guard let pool = adaptor.pixelBufferPool else {
                throw AppError(.render, 1, messageKey: "error.render.export", detail: "no pixel buffer pool")
            }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let pixelBuffer = buffer else {
                throw AppError(.render, 1, messageKey: "error.render.export", detail: "pixel buffer")
            }
            let time = Double(frame) / Double(fps)
            autoreleasepool {
                if let image = composer.render(at: time) {
                    Self.copy(image, into: pixelBuffer)
                } else {
                    Self.fill(pixelBuffer, color: NSColor.black)
                }
            }
            let pts = CMTime(value: Int64(frame), timescale: Int32(fps))
            guard adaptor.append(pixelBuffer, withPresentationTime: pts) else {
                throw AppError(.render, 1, messageKey: "error.render.export", detail: writer.error?.localizedDescription ?? "append \(frame)")
            }
            if frame % 30 == 0 {
                progress(Double(frame) / Double(frameCount), "export.stage.frames")
            }
        }
        input.markAsFinished()
        writer.finishWriting {}
        // The completion handler normally fires in well under a second. Poll in
        // short slices so Cancel and task cancellation stay responsive instead
        // of blocking a thread for up to two minutes.
        let finishDeadline = Date().addingTimeInterval(120)
        while writer.status == .writing {
            try Task.checkCancellation()
            guard Date() < finishDeadline else {
                writer.cancelWriting()
                throw AppError(.render, 1, messageKey: "error.render.export", detail: "finishWriting timed out")
            }
            usleep(10_000)
        }
        guard writer.status == .completed else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: writer.error?.localizedDescription ?? "writer \(writer.status.rawValue)")
        }
        let elapsed = Date().timeIntervalSince(started)
        DebugLogger.shared.perf("Export", String(format: "%@ video %.1fs (%d frames, %.1f fps)", aspect.label, elapsed, frameCount, Double(frameCount) / max(elapsed, 0.001)))
        completed = true
        return url
    }

    private static func copy(_ image: CGImage, into pixelBuffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let context = CGContext(
            data: base,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    private static func fill(_ pixelBuffer: CVPixelBuffer, color: NSColor) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        guard let context = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: Mux

    private func mux(videoURL: URL, audioURL: URL, to outputURL: URL) async throws {
        let audioM4A = fileManager.temporaryDirectory
            .appendingPathComponent("GadgetCut-audio-\(UUID().uuidString).m4a")
        defer { try? fileManager.removeItem(at: audioM4A) }

        let audioAsset = AVURLAsset(url: audioURL)
        guard let audioExporter = AVAssetExportSession(asset: audioAsset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "audio exporter")
        }
        try await audioExporter.export(to: audioM4A, as: .m4a)

        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let videoDuration = try await videoAsset.load(.duration)
        guard let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "video track")
        }
        let videoRange = CMTimeRange(start: .zero, duration: videoDuration)
        try videoTrack.insertTimeRange(videoRange, of: sourceVideo, at: .zero)

        let m4aAsset = AVURLAsset(url: audioM4A)
        let audioDuration = try await m4aAsset.load(.duration)
        if let sourceAudio = try await m4aAsset.loadTracks(withMediaType: .audio).first,
           let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let range = CMTimeRange(start: .zero, duration: CMTimeMinimum(audioDuration, videoDuration))
            try audioTrack.insertTimeRange(range, of: sourceAudio, at: .zero)
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "mux exporter")
        }
        // Write beside the destination first. A failed or cancelled mux must
        // never leave a truncated MP4 at the final path.
        let temporary = outputURL.deletingLastPathComponent()
            .appendingPathComponent(".\(outputURL.deletingPathExtension().lastPathComponent)-\(UUID().uuidString).mp4")
        defer { try? fileManager.removeItem(at: temporary) }
        exporter.shouldOptimizeForNetworkUse = true
        try await exporter.export(to: temporary, as: .mp4)
        if fileManager.fileExists(atPath: outputURL.path) {
            _ = try fileManager.replaceItemAt(outputURL, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: outputURL)
        }
    }

    // MARK: Audio mix

    /// Project music wins over the settings default; both must exist on disk.
    private func resolvedBGMPath(project: Project, settings: AppSettings) -> String? {
        let path = project.bgm?.path ?? (settings.bgmPath.isEmpty ? nil : settings.bgmPath)
        guard let path, fileManager.fileExists(atPath: path) else { return nil }
        return path
    }

    private func mixAudio(
        project: Project,
        settings: AppSettings,
        timeline: Timeline,
        prepared: [PreparedScene]
    ) throws -> URL {
        let sampleRate = 48_000.0
        let totalFrames = max(1, Int(ceil(timeline.totalDuration * sampleRate)))
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)),
              let channels = buffer.floatChannelData else {
            throw AppError(.audio, 1, messageKey: "error.render.export", detail: "mix buffer")
        }
        buffer.frameLength = AVAudioFrameCount(totalFrames)
        memset(channels[0], 0, totalFrames * MemoryLayout<Float>.size)
        memset(channels[1], 0, totalFrames * MemoryLayout<Float>.size)

        var narrationMask = [Float](repeating: 0, count: totalFrames)
        let audioByScene = Dictionary(uniqueKeysWithValues: prepared.compactMap { item in
            item.audioURL.map { (item.scene.id, $0) }
        })

        for timed in timeline.scenes {
            guard timed.scene.kind != .intro, timed.scene.kind != .outro,
                  let audioURL = audioByScene[timed.scene.id] else { continue }
            let startFrame = Int((timed.start + 0.08) * sampleRate)
            let audio = try readMonoWav(audioURL)
            let count = min(audio.count, totalFrames - startFrame)
            guard count > 0 else { continue }
            // A synthesized tail can end mid-waveform (or be cut by the export
            // length), so ramp each narration in and out over 8 ms to remove
            // the discontinuity click at every scene boundary.
            let fadeFrames = max(1, min(Int(0.008 * sampleRate), count / 4))
            for index in 0..<count {
                var gain: Float = 1
                if index < fadeFrames {
                    gain = Float(index) / Float(fadeFrames)
                } else if index >= count - fadeFrames {
                    gain = Float(count - index) / Float(fadeFrames)
                }
                let sample = audio[index] * gain
                channels[0][startFrame + index] += sample
                channels[1][startFrame + index] += sample
                narrationMask[startFrame + index] = 1
            }
        }

        // BGM, looped to the film length with a 12 dB duck under narration.
        if let bgmPath = resolvedBGMPath(project: project, settings: settings) {
            do {
                let music = try readStereo(url: URL(fileURLWithPath: bgmPath))
                guard !music.left.isEmpty else { throw AppError(.audio, 1, messageKey: "error.render.export", detail: "empty music") }
                // Crossfade the loop tail into the head so the seam is
                // continuous instead of a hard jump every time the BGM wraps.
                var loopLeft = music.left
                var loopRight = music.right
                let seam = max(1, min(Int(0.02 * sampleRate), loopLeft.count / 8))
                if loopLeft.count > seam * 2 {
                    let tailStart = loopLeft.count - seam
                    for index in 0..<seam {
                        let t = Float(index) / Float(seam)
                        loopLeft[index] = loopLeft[index] * t + loopLeft[tailStart + index] * (1 - t)
                        loopRight[index] = loopRight[index] * t + loopRight[tailStart + index] * (1 - t)
                    }
                    loopLeft.removeLast(seam)
                    loopRight.removeLast(seam)
                }
                let volumeDB = project.bgm?.volumeDB ?? settings.bgmVolumeDB
                let baseGain = Float(pow(10, volumeDB / 20))
                let duckGain = settings.bgmDucking ? Float(pow(10, -12.0 / 20)) : 1
                let ramp = Float(exp(-1.0 / (0.2 * sampleRate)))
                var envelope: Float = 1
                for frame in 0..<totalFrames {
                    let target: Float = (settings.bgmDucking && narrationMask[frame] > 0.5) ? duckGain : 1
                    envelope = target + (envelope - target) * ramp
                    let musicIndex = frame % loopLeft.count
                    channels[0][frame] += loopLeft[musicIndex] * baseGain * envelope
                    channels[1][frame] += loopRight[musicIndex] * baseGain * envelope
                }
                DebugLogger.shared.info("Export", "BGM mixed · \(URL(fileURLWithPath: bgmPath).lastPathComponent) · \(Int(volumeDB)) dB")
            } catch {
                DebugLogger.shared.warn("Export", "BGM skipped: \(error.localizedDescription)")
            }
        }

        // Transition SFX. Synthesized waveforms are generated at runtime, so no
        // sound files are bundled; a user/CC0 path overrides the style.
        if let sfx = project.sfx, sfx.isEnabled {
            let samples = TransitionSFX.samples(settings: sfx, sampleRate: sampleRate)
            if !samples.isEmpty {
                let gain = Float(pow(10, sfx.clampedVolumeDB / 20))
                let lead = TransitionSFX.leadIn(settings: sfx)
                var lastEnd = -Double.greatestFiniteMagnitude
                for timed in timeline.scenes.dropFirst() {
                    let start = timed.start - lead
                    guard start >= 0.02, start - lastEnd >= 0.08 else { continue }
                    let startFrame = Int(start * sampleRate)
                    let count = min(samples.count, totalFrames - startFrame)
                    guard startFrame >= 0, count > 0 else { continue }
                    for index in 0..<count {
                        channels[0][startFrame + index] += samples[index] * gain
                        channels[1][startFrame + index] += samples[index] * gain
                    }
                    lastEnd = start + Double(count) / sampleRate
                }
                DebugLogger.shared.info("Export", "SFX mixed · \(sfx.style.rawValue) · \(Int(sfx.clampedVolumeDB)) dB")
            }
        }

        Loudness.normalize(buffer: buffer, targetLUFS: -14, ceilingDBTP: -1.5)

        let url = fileManager.temporaryDirectory
            .appendingPathComponent("GadgetCut-mix-\(UUID().uuidString).wav")
        try? fileManager.removeItem(at: url)
        let output = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try output.write(from: buffer)
        return url
    }

    /// `AVAudioFile.read(into:)` stops at the last full 1024-frame packet and
    /// silently omits the remainder. The omitted tail can end mid-waveform and
    /// is audible as a click at every narration cut. Read exact chunks until the
    /// declared frame count has been consumed.
    /// Internal so the partial-final-block regression test can call it.
    func readAudioBuffer(_ url: URL) throws -> (format: AVAudioFormat, count: Int, buffer: AVAudioPCMBuffer)? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = Int(file.length)
        guard total > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)) else {
            return nil
        }
        var written = 0
        while written < total {
            let request = AVAudioFrameCount(min(total - written, 16_384))
            guard let chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: request) else { break }
            try file.read(into: chunk, frameCount: request)
            let received = Int(chunk.frameLength)
            guard received > 0,
                  let source = chunk.floatChannelData,
                  let destination = buffer.floatChannelData else { break }
            for channel in 0..<Int(format.channelCount) {
                memcpy(destination[channel] + written, source[channel], received * MemoryLayout<Float>.size)
            }
            written += received
            // A read may return fewer frames than requested even before EOF.
            // Keep going: the next request asks for the exact remainder, which
            // is the only form the final partial packet accepts.
            if received == 0 { break }
        }
        guard written > 0 else { return nil }
        buffer.frameLength = AVAudioFrameCount(written)
        return (format, written, buffer)
    }

    private func readMonoWav(_ url: URL) throws -> [Float] {
        guard let audio = try readAudioBuffer(url), audio.count > 0,
              let data = audio.buffer.floatChannelData else { return [] }
        let format = audio.format
        let count = audio.count
        var output = [Float](repeating: 0, count: count)
        let channelCount = Int(format.channelCount)
        for index in 0..<count {
            var value: Float = 0
            for channel in 0..<channelCount {
                value += data[channel][index]
            }
            output[index] = value / Float(max(channelCount, 1))
        }
        if Int(format.sampleRate) != 48_000 {
            output = Self.resample(output, from: format.sampleRate, to: 48_000)
        }
        return output
    }

    private func readStereo(url: URL) throws -> (left: [Float], right: [Float]) {
        guard let audio = try readAudioBuffer(url), audio.count > 0,
              let data = audio.buffer.floatChannelData else { return ([], []) }
        let format = audio.format
        let count = audio.count
        let channelCount = Int(format.channelCount)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        for index in 0..<count {
            left[index] = data[0][index]
            right[index] = channelCount > 1 ? data[1][index] : data[0][index]
        }
        if Int(format.sampleRate) != 48_000 {
            left = Self.resample(left, from: format.sampleRate, to: 48_000)
            right = Self.resample(right, from: format.sampleRate, to: 48_000)
        }
        return (left, right)
    }

    private static func resample(_ samples: [Float], from: Double, to: Double) -> [Float] {
        guard from > 0, to > 0, abs(from - to) > 1, !samples.isEmpty else { return samples }
        let ratio = to / from
        let outputCount = max(1, Int(Double(samples.count) * ratio))
        var output = [Float](repeating: 0, count: outputCount)
        for index in 0..<outputCount {
            let source = Double(index) / ratio
            let lower = min(samples.count - 1, max(0, Int(source)))
            let upper = min(samples.count - 1, lower + 1)
            let fraction = Float(source - Double(lower))
            output[index] = samples[lower] * (1 - fraction) + samples[upper] * fraction
        }
        return output
    }

    // MARK: Output naming

    // MARK: Sidecars

    /// Renders the hook scene as a still. The composition is the same one used
    /// for the preview and the video, so the thumbnail matches the film's look.
    private func writeThumbnail(
        project: Project,
        aspect: Aspect,
        timeline: Timeline,
        language: AppLanguage,
        channelName: String,
        to url: URL
    ) throws {
        let composer = FrameComposer(
            project: project,
            aspect: aspect,
            timeline: timeline,
            size: aspect.pixelSize,
            useVideoFrames: false,
            language: language,
            channelName: channelName
        )
        let hook = timeline.scenes.first { $0.scene.kind == .hook }
            ?? timeline.scenes.first { $0.scene.kind != .intro && $0.scene.kind != .outro }
            ?? timeline.scenes.first
        guard let hook else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "no thumbnail scene")
        }
        let local = min(max(hook.duration * 0.35, 0.5), max(hook.duration - 0.05, 0.5))
        guard let image = composer.render(at: hook.start + local) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "thumbnail frame")
        }
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "thumbnail png")
        }
        try data.write(to: url, options: .atomic)
    }

    /// Writes one thumbnail-studio poster. The design already carries every
    /// layer position, so the file is a straight 1080×1920 render.
    private func writeDesignThumbnail(design: ThumbnailDesign, to url: URL) throws {
        guard let data = ThumbnailComposer.pngData(for: design) else {
            throw AppError(.render, 1, messageKey: "error.render.export", detail: "design thumbnail png")
        }
        try data.write(to: url, options: .atomic)
    }

    /// One base name for a whole export run: `{slug}-{yyyyMMdd-HHmm}`. A
    /// counter is added when a previous run in the same minute used it, so
    /// sidecars and videos from different runs never mix.
    private static let runStampLock = NSLock()
    private static let runStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter
    }()

    private func runStamp() -> String {
        Self.runStampLock.lock()
        defer { Self.runStampLock.unlock() }
        return Self.runStampFormatter.string(from: Date())
    }

    private func uniqueRunBase(folder: URL, title: String) -> String {
        let slug = Self.slug(title)
        let stamp = runStamp()
        let existing = Set((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? [])
        var base = "\(slug)-\(stamp)"
        var counter = 2
        while existing.contains(where: { $0.hasPrefix(base) }) {
            base = "\(slug)-\(stamp)-\(counter)"
            counter += 1
        }
        return base
    }

    private func uniqueOutputURL(folder: URL, runBase: String, aspect: Aspect) -> URL {
        let base = "\(runBase)-\(aspect.rawValue)"
        var candidate = folder.appendingPathComponent("\(base).mp4")
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base)-\(counter).mp4")
            counter += 1
        }
        return candidate
    }

    static func slug(_ title: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = title
            .lowercased()
            .components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .joined(separator: "-")
            .unicodeScalars
            .filter { allowed.contains($0) }
            .map(String.init)
            .joined()
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return String((trimmed.isEmpty ? "gadgetcut" : trimmed).prefix(48))
    }
}

// MARK: - Loudness (ITU-R BS.1770)

enum Loudness {
    /// Applies gain to hit the requested integrated loudness, then scales down
    /// if the result would exceed the true-peak ceiling.
    static func normalize(buffer: AVAudioPCMBuffer, targetLUFS: Double, ceilingDBTP: Double) {
        guard let channels = buffer.floatChannelData else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        // Measure and apply gain directly on the channel buffers instead of
        // copying the whole mix into two temporary arrays.
        let left = UnsafeBufferPointer(start: channels[0], count: count)
        let right = UnsafeBufferPointer(start: channels[1], count: count)
        let measured = integratedLUFS(left: left, right: right, sampleRate: 48_000)
        guard measured.isFinite, measured > -70 else { return }
        var gainDB = targetLUFS - measured
        var peak = max(peakLevel(left), peakLevel(right))
        let ceiling = Float(pow(10, ceilingDBTP / 20))
        if peak > 0 {
            let projected = peak * Float(pow(10, gainDB / 20))
            if projected > ceiling {
                gainDB -= 20 * log10(Double(projected / ceiling))
            }
        }
        let gain = Float(pow(10, gainDB / 20))
        for index in 0..<count {
            channels[0][index] *= gain
            channels[1][index] *= gain
        }
        peak = max(peakLevel(left), peakLevel(right))
        DebugLogger.shared.perf(
            "Audio",
            String(format: "loudness %.1f LUFS → %.1f LUFS · gain %+.1f dB · peak %.1f dBFS", measured, targetLUFS, gainDB, 20 * log10(Double(max(peak, 0.0001))))
        )
    }

    private static func peakLevel(_ samples: UnsafeBufferPointer<Float>) -> Float {
        var peak: Float = 0
        for sample in samples {
            peak = max(peak, abs(sample))
        }
        return peak
    }

    private static func integratedLUFS(left: UnsafeBufferPointer<Float>, right: UnsafeBufferPointer<Float>, sampleRate: Double) -> Double {
        let filteredLeft = kWeighted(left, sampleRate: sampleRate)
        let filteredRight = kWeighted(right, sampleRate: sampleRate)
        let blockSize = Int(0.4 * sampleRate)
        let hop = Int(0.1 * sampleRate)
        guard blockSize > 0, filteredLeft.count >= blockSize else { return -.infinity }
        var blockPowers: [Double] = []
        var index = 0
        while index + blockSize <= filteredLeft.count {
            var sum = 0.0
            for offset in 0..<blockSize {
                let l = Double(filteredLeft[index + offset])
                let r = Double(filteredRight[index + offset])
                sum += l * l + r * r
            }
            blockPowers.append(sum / Double(blockSize))
            index += hop
        }
        guard !blockPowers.isEmpty else { return -.infinity }
        let absoluteGate = pow(10, (-70.0 + 0.691) / 10)
        let aboveAbsolute = blockPowers.filter { $0 > absoluteGate }
        guard !aboveAbsolute.isEmpty else { return -.infinity }
        let meanAbsolute = aboveAbsolute.reduce(0, +) / Double(aboveAbsolute.count)
        let relativeGate = meanAbsolute * pow(10, -10.0 / 10)
        let gated = aboveAbsolute.filter { $0 > relativeGate }
        guard !gated.isEmpty else { return -.infinity }
        let mean = gated.reduce(0, +) / Double(gated.count)
        return -0.691 + 10 * log10(mean)
    }

    private static func kWeighted(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> [Float] {
        guard Int(sampleRate) == 48_000 else { return Array(samples) }
        var output = [Float](repeating: 0, count: samples.count)
        var stage1 = Biquad(
            b0: 1.53512485958697, b1: -2.69169618940638, b2: 1.19839281085285,
            a0: 1, a1: -1.69065929318241, a2: 0.73248077421585
        )
        var stage2 = Biquad(
            b0: 1.0, b1: -2.0, b2: 1.0,
            a0: 1, a1: -1.99004745483398, a2: 0.99007225036621
        )
        for index in samples.indices {
            let first = stage1.process(samples[index])
            output[index] = stage2.process(first)
        }
        return output
    }

    private struct Biquad {
        let b0: Double
        let b1: Double
        let b2: Double
        let a1: Double
        let a2: Double
        private var x1: Double = 0
        private var x2: Double = 0
        private var y1: Double = 0
        private var y2: Double = 0

        init(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
            self.b0 = b0 / a0
            self.b1 = b1 / a0
            self.b2 = b2 / a0
            self.a1 = a1 / a0
            self.a2 = a2 / a0
        }

        mutating func process(_ input: Float) -> Float {
            let x = Double(input)
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            return Float(y)
        }
    }
}
