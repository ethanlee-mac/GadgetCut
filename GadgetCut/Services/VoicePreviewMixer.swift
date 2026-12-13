import AVFoundation
import CryptoKit
import Foundation

// MARK: - VoicePreviewMixer

/// Builds the narration track the compose transport plays while the timeline
/// runs. It uses the exact same TTS cache Export fills, so nothing is
/// synthesized twice and the preview voice is the exported voice.
///
/// Scene lengths are measured from the cached narration with the same rule
/// Export uses (`SceneTiming.narration`), and the caller adopts the returned
/// timeline, so the preview cuts on the frame the film cuts on. A sentence that
/// still runs past its scene is faded out over 8 ms and cut at the boundary.
enum VoicePreviewMixer {
    struct Track {
        let url: URL
        let key: String
        /// The lengths the clips were placed at, measured from the same TTS
        /// cache Export uses. Applying this to the transport is what makes the
        /// preview cut where the film cuts.
        let timeline: Timeline
    }

    /// 80 ms of air before speech, mirroring the export mix.
    static let startOffset = 0.08
    private static let fadeSeconds = 0.008
    private static let sampleRate = 48_000.0

    /// Changes whenever the heard result would change: wording, order, scene
    /// length, or any voice setting folded into the TTS cache key.
    static func trackKey(
        timeline: Timeline,
        configuration: TTSService.Configuration,
        tts: TTSService
    ) -> String {
        var parts: [String] = ["preview-mix-v1"]
        for timed in timeline.scenes {
            let text = timed.scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
            parts.append(
                [
                    timed.scene.id.uuidString,
                    String(format: "%.3f", timed.start),
                    String(format: "%.3f", timed.end),
                    text,
                    tts.cacheKey(text: text, configuration: configuration)
                ].joined(separator: "|")
            )
        }
        return parts.joined(separator: "\n")
    }

    /// Synthesizes missing sentences (cache hits are instant), then writes one
    /// mixed track. Returns `nil` when no scene produced usable audio.
    static func makeTrack(
        timeline: Timeline,
        configuration: TTSService.Configuration,
        tts: TTSService,
        key: String
    ) async throws -> Track? {
        let directory = cacheDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cachedURL = fileURL(for: key, in: directory)
        if FileManager.default.fileExists(atPath: cachedURL.path) {
            // The key already covers every scene start, so the caller's plan
            // is the plan the file was rendered from.
            cleanup(directory: directory, keeping: cachedURL)
            return Track(url: cachedURL, key: key, timeline: timeline)
        }

        var clips: [UUID: URL] = [:]
        var clipDurations: [UUID: Double] = [:]
        var failures = 0
        for timed in timeline.scenes {
            try Task.checkCancellation()
            // Cards are silent by design; only the script is narrated.
            guard !FilmTimeline.isCard(timed.scene) else { continue }
            let text = timed.scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            do {
                let audio = try await tts.synthesize(text: text, configuration: configuration)
                clips[timed.scene.id] = audio.url
                clipDurations[timed.scene.id] = audio.duration
            } catch {
                failures += 1
                DebugLogger.shared.warn(
                    "Preview",
                    "voice failed for scene \(timed.scene.id.uuidString.prefix(8)): \(error.localizedDescription)"
                )
            }
        }

        // A scene that failed keeps the length it was edited at, exactly like
        // Export, so one bad sentence never shifts the rest of the film.
        var durations: [UUID: Double] = [:]
        for timed in timeline.scenes {
            let scene = timed.scene
            if FilmTimeline.isCard(scene) {
                durations[scene.id] = scene.duration
            } else if scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                durations[scene.id] = SceneTiming.silent(sceneDuration: scene.duration)
            } else if let audioDuration = clipDurations[scene.id] {
                durations[scene.id] = SceneTiming.narration(audioDuration: audioDuration)
            } else {
                durations[scene.id] = SceneTiming.fallback(estimated: scene.estimatedDuration)
            }
        }
        let placedTimeline = PreviewTimeline.build(scenes: timeline.scenes.map(\.scene), durations: durations)
        // Fresh synthesis may have produced different lengths than the plan
        // the caller estimated. Store the file under the key the next call
        // will compute, not the one this call started from.
        let finalKey = trackKey(timeline: placedTimeline, configuration: configuration, tts: tts)
        let url = fileURL(for: finalKey, in: directory)

        let placed = try render(timeline: placedTimeline, clips: clips, to: url)
        guard placed > 0 else {
            if failures > 0 {
                DebugLogger.shared.warn("Preview", "voice track unavailable · \(failures) scene(s) failed")
            }
            return nil
        }
        cleanup(directory: directory, keeping: url)
        return Track(url: url, key: finalKey, timeline: placedTimeline)
    }

    /// Places each clip at `scene.start + 0.08` in one 48 kHz stereo file.
    /// Internal so a regression test can feed fixture audio without TTS.
    @discardableResult
    static func render(timeline: Timeline, clips: [UUID: URL], to url: URL) throws -> Int {
        let totalFrames = max(1, Int(ceil(timeline.totalDuration * sampleRate)))
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 2,
            interleaved: false
        ),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)),
            let channels = buffer.floatChannelData else {
            return 0
        }
        buffer.frameLength = AVAudioFrameCount(totalFrames)
        memset(channels[0], 0, totalFrames * MemoryLayout<Float>.size)
        memset(channels[1], 0, totalFrames * MemoryLayout<Float>.size)

        var placed = 0
        for timed in timeline.scenes {
            guard let clipURL = clips[timed.scene.id] else { continue }
            let samples: [Float]
            do {
                samples = try mono48k(clipURL)
            } catch {
                DebugLogger.shared.warn("Preview", "clip read failed: \(error.localizedDescription)")
                continue
            }
            guard !samples.isEmpty else { continue }

            let startFrame = max(0, Int(((timed.start + startOffset) * sampleRate).rounded()))
            let sceneEndFrame = min(totalFrames, Int((timed.end * sampleRate).rounded()))
            let available = min(totalFrames - startFrame, sceneEndFrame - startFrame)
            let count = min(samples.count, available)
            guard startFrame < totalFrames, count > 0 else { continue }

            // A cut at the scene boundary ends mid-waveform; ramp the last
            // milliseconds so the preview does not click between scenes.
            let fadeFrames = max(1, min(Int(fadeSeconds * sampleRate), count / 4))
            for index in 0..<count {
                var gain: Float = 1
                if index < fadeFrames {
                    gain = Float(index) / Float(fadeFrames)
                } else if index >= count - fadeFrames {
                    gain = Float(count - index) / Float(fadeFrames)
                }
                let sample = samples[index] * gain
                channels[0][startFrame + index] += sample
                channels[1][startFrame + index] += sample
            }
            placed += 1
        }

        guard placed > 0 else { return 0 }
        try? FileManager.default.removeItem(at: url)
        do {
            let output = try AVAudioFile(
                forWriting: url,
                settings: format.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            try output.write(from: buffer)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return placed
    }

    // MARK: Audio loading

    /// `AVAudioFile.read(into:)` drops the final partial packet, which is
    /// audible as a click. Read exact chunks until the declared length is
    /// consumed, then average to mono and resample to the mix rate.
    private static func mono48k(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = Int(file.length)
        guard total > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)) else {
            return []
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
        }
        guard written > 0, let data = buffer.floatChannelData else { return [] }

        var output = [Float](repeating: 0, count: written)
        let channelCount = Int(format.channelCount)
        for index in 0..<written {
            var value: Float = 0
            for channel in 0..<channelCount {
                value += data[channel][index]
            }
            output[index] = value / Float(max(channelCount, 1))
        }
        if Int(format.sampleRate) != Int(sampleRate) {
            output = resample(output, from: format.sampleRate, to: sampleRate)
        }
        return output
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
            output[index] = samples[lower] + (samples[upper] - samples[lower]) * fraction
        }
        return output
    }

    // MARK: Files

    private static func fileURL(for key: String, in directory: URL) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appendingPathComponent("preview-\(hash.prefix(24)).caf")
    }

    private static func cacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("GadgetCut/tts/preview", isDirectory: true)
    }

    /// Keeps the current track and drops preview mixes older than a day, so
    /// editing text does not grow Application Support forever.
    private static func cleanup(directory: URL, keeping current: URL) {
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        for entry in entries where entry != current {
            guard entry.pathExtension == "caf" else { continue }
            let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff {
                try? manager.removeItem(at: entry)
            }
        }
    }
}
