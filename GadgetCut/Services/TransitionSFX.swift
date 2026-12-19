import AVFoundation
import Foundation

/// Short-time RMS onset detection for BGM. No external dependency: the app
/// already links AVFoundation and only needs beat positions close enough to
/// slide a cut by a few frames.
enum BeatAnalyzer {
    /// Returns onset times in seconds, sorted ascending.
    static func onsets(in url: URL, minimumGap: Double = 0.18) -> [Double] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let total = Int(file.length)
        guard total > 0, sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else {
            return []
        }

        let hop = 1024
        var energies: [Float] = []
        var sum: Double = 0
        var filled = 0
        while file.framePosition < file.length {
            do {
                try file.read(into: buffer, frameCount: 8192)
            } catch {
                break
            }
            let frames = Int(buffer.frameLength)
            guard frames > 0, let data = buffer.floatChannelData else { break }
            let channels = max(1, Int(format.channelCount))
            for frame in 0..<frames {
                var sample: Float = 0
                for channel in 0..<channels {
                    sample += data[channel][frame]
                }
                sample /= Float(channels)
                sum += Double(sample * sample)
                filled += 1
                if filled == hop {
                    energies.append(Float((sum / Double(hop)).squareRoot()))
                    sum = 0
                    filled = 0
                }
            }
        }
        if filled > hop / 4 {
            energies.append(Float((sum / Double(filled)).squareRoot()))
        }
        return peaks(from: energies, hop: hop, sampleRate: sampleRate, minimumGap: minimumGap)
    }

    /// Slides each interior cut to the nearest onset within `window`, but never
    /// below `minimums` so a narration tail is not clipped. Intro/outro card
    /// boundaries can be snapped too; callers pass a card minimum like 0.8 s.
    static func snap(
        durations: [Double],
        minimums: [Double],
        onsets: [Double],
        window: Double = 0.4
    ) -> [Double] {
        guard durations.count == minimums.count,
              durations.count > 1,
              !onsets.isEmpty else { return durations }
        var result = durations
        var prefix: Double = 0
        for index in 0..<(result.count - 1) {
            let boundary = prefix + result[index]
            if let nearest = onsets.min(by: { abs($0 - boundary) < abs($1 - boundary) }),
               abs(nearest - boundary) <= window {
                let candidate = nearest - prefix
                if candidate >= minimums[index] {
                    result[index] = candidate
                }
            }
            prefix += result[index]
        }
        return result
    }

    private static func peaks(
        from energies: [Float],
        hop: Int,
        sampleRate: Double,
        minimumGap: Double
    ) -> [Double] {
        guard energies.count > 4 else { return [] }
        var flux = [Float](repeating: 0, count: energies.count)
        for index in 1..<energies.count {
            flux[index] = max(0, energies[index] - energies[index - 1])
        }
        let mean = flux.reduce(0, +) / Float(flux.count)
        let variance = flux.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(flux.count)
        let threshold = mean + 1.2 * variance.squareRoot()

        var result: [Double] = []
        var last = -Double.greatestFiniteMagnitude
        for index in 1..<(flux.count - 1) {
            guard flux[index] > threshold,
                  flux[index] >= flux[index - 1],
                  flux[index] >= flux[index + 1] else { continue }
            let time = Double(index) * Double(hop) / sampleRate
            if time - last >= minimumGap {
                result.append(time)
                last = time
            }
        }
        return result
    }
}

/// Builds scene-transition sounds during export. The synthesized waves are
/// generated from math at runtime; GadgetCut bundles no SFX media. A user file
/// or CC0 file in `customPath` always wins when it decodes successfully, and
/// the default style stays `.none` so existing projects export unchanged.
enum TransitionSFX {
    /// A whoosh peaks on the cut, so it starts slightly earlier. Pop and click
    /// land exactly on the cut, and a custom file is assumed to be cut-aligned.
    static func leadIn(for style: SFXStyle) -> Double {
        style == .whoosh ? 0.28 : 0
    }

    static func leadIn(settings: TransitionSFXSettings) -> Double {
        if let path = settings.customPath, !path.isEmpty,
           FileManager.default.fileExists(atPath: path) {
            return 0
        }
        return leadIn(for: settings.style)
    }

    static func duration(style: SFXStyle, intensity: Double) -> Double {
        let value = min(max(intensity, 0.1), 1)
        switch style {
        case .none:
            return 0
        case .whoosh:
            return 0.42 + 0.22 * value
        case .pop:
            return 0.16 + 0.06 * value
        case .click:
            return 0.05 + 0.02 * value
        }
    }

    static func samples(settings: TransitionSFXSettings, sampleRate: Double) -> [Float] {
        guard settings.isEnabled, sampleRate > 0 else { return [] }
        let intensity = Float(settings.clampedIntensity)

        if let path = settings.customPath, !path.isEmpty,
           let loaded = loadMono(path: path, sampleRate: sampleRate),
           !loaded.isEmpty {
            let gain = 0.55 + 0.45 * intensity
            return loaded.map { $0 * gain }
        }

        switch settings.style {
        case .none:
            return []
        case .whoosh:
            return whoosh(sampleRate: sampleRate, intensity: intensity)
        case .pop:
            return pop(sampleRate: sampleRate, intensity: intensity)
        case .click:
            return click(sampleRate: sampleRate, intensity: intensity)
        }
    }

    // MARK: Synth

    private static func whoosh(sampleRate: Double, intensity: Float) -> [Float] {
        let count = max(1, Int(duration(style: .whoosh, intensity: Double(intensity)) * sampleRate))
        var noise = Noise()
        var low: Float = 0
        var output = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let t = Float(index) / Float(count)
            let envelope = pow(sin(.pi * t), 1.4)
            // Sweep the one-pole cutoff upward, so the noise brightens into
            // the cut instead of sounding like a static hiss.
            let brightness = 0.015 + 0.42 * t * t
            low += (noise.next() - low) * brightness
            output[index] = low * envelope
        }
        return normalize(output, peak: 0.55 + 0.25 * intensity)
    }

    private static func pop(sampleRate: Double, intensity: Float) -> [Float] {
        let count = max(1, Int(duration(style: .pop, intensity: Double(intensity)) * sampleRate))
        var output = [Float](repeating: 0, count: count)
        var phase: Float = 0
        for index in 0..<count {
            let seconds = Float(index) / Float(sampleRate)
            let progress = Float(index) / Float(count)
            let frequency = 620 * exp(-6 * progress) + 140
            phase += 2 * .pi * frequency / Float(sampleRate)
            let envelope = exp(-16 * seconds)
            output[index] = sin(phase) * envelope
        }
        return normalize(output, peak: 0.6 + 0.2 * intensity)
    }

    private static func click(sampleRate: Double, intensity: Float) -> [Float] {
        let count = max(1, Int(duration(style: .click, intensity: Double(intensity)) * sampleRate))
        var noise = Noise()
        var previous: Float = 0
        var output = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let seconds = Float(index) / Float(sampleRate)
            let sample = noise.next()
            let high = sample - previous
            previous = sample
            output[index] = high * exp(-90 * seconds)
        }
        return normalize(output, peak: 0.5 + 0.25 * intensity)
    }

    private static func normalize(_ samples: [Float], peak target: Float) -> [Float] {
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0 else { return samples }
        let gain = target / peak
        return samples.map { $0 * gain }
    }

    // MARK: User file

    /// Decodes up to two seconds of a user/CC0 file, trims leading and trailing
    /// silence, then linearly resamples to the export rate.
    static func loadMono(path: String, sampleRate: Double, maxDuration: Double = 2.0) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else { return nil }
        let format = file.processingFormat
        let nativeRate = format.sampleRate
        guard nativeRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { return nil }
        let limit = max(1, Int(maxDuration * nativeRate))
        var mono: [Float] = []
        mono.reserveCapacity(min(limit, Int(file.length)))

        while file.framePosition < file.length, mono.count < limit {
            do {
                try file.read(into: buffer, frameCount: 8192)
            } catch {
                break
            }
            let frames = Int(buffer.frameLength)
            guard frames > 0, let data = buffer.floatChannelData else { break }
            let channels = max(1, Int(format.channelCount))
            for frame in 0..<frames where mono.count < limit {
                var sample: Float = 0
                for channel in 0..<channels {
                    sample += data[channel][frame]
                }
                mono.append(sample / Float(channels))
            }
        }
        guard !mono.isEmpty else { return nil }

        trimSilence(&mono)
        guard !mono.isEmpty else { return nil }

        let resampled: [Float]
        if abs(nativeRate - sampleRate) < 0.5 {
            resampled = mono
        } else {
            let outCount = max(1, Int(Double(mono.count) * sampleRate / nativeRate))
            var output = [Float](repeating: 0, count: outCount)
            for index in 0..<outCount {
                let position = Double(index) * Double(mono.count) / Double(outCount)
                let lower = Int(position)
                let upper = min(lower + 1, mono.count - 1)
                let fraction = Float(position - Double(lower))
                output[index] = mono[lower] * (1 - fraction) + mono[upper] * fraction
            }
            resampled = output
        }
        return fadeEdges(resampled, sampleRate: sampleRate)
    }

    private static func trimSilence(_ samples: inout [Float], threshold: Float = 0.004) {
        var start = 0
        while start < samples.count, abs(samples[start]) < threshold {
            start += 1
        }
        var end = samples.count
        while end > start, abs(samples[end - 1]) < threshold {
            end -= 1
        }
        guard end - start > 32 else { return }
        samples = Array(samples[start..<end])
    }

    private static func fadeEdges(_ samples: [Float], sampleRate: Double) -> [Float] {
        var output = samples
        let fade = max(1, min(Int(0.002 * sampleRate), output.count / 4))
        for index in 0..<fade {
            let gain = Float(index) / Float(fade)
            output[index] *= gain
            output[output.count - 1 - index] *= gain
        }
        return output
    }

    private struct Noise {
        private var state: UInt32 = 0x9E37_79B9

        mutating func next() -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }
}
