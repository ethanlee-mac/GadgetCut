// make-bgm.swift — generates original, license-free BGM loops for GadgetCut.
//
// These tracks are synthesized from scratch (no samples, no third-party
// material), so they can be used without attribution. The exporter loops BGM
// with a 20 ms crossfade seam, so the loops stay steady at the boundaries:
// no fade in/out is applied.
//
// Usage: swift tools/audio/make-bgm.swift [outputDir]
// Default output: ~/Library/Application Support/GadgetCut/music

import Foundation

// MARK: - DSP helpers

let sampleRate = 44_100

struct LCG {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let value = Float((state >> 33) & 0xFFFFFF) / Float(0xFFFFFF)
        return value * 2 - 1
    }
}

func midiToHz(_ note: Double) -> Double {
    440 * pow(2, (note - 69) / 12)
}

/// Simple one-pole low-pass.
struct LowPass {
    var y: Double = 0
    let alpha: Double
    init(cutoff: Double) {
        alpha = 1 - exp(-2 * Double.pi * cutoff / Double(sampleRate))
    }
    mutating func process(_ x: Double) -> Double {
        y += alpha * (x - y)
        return y
    }
}

/// Stereo bus with simple pan.
final class Bus {
    var left: [Double]
    var right: [Double]
    let count: Int

    init(seconds: Double) {
        count = Int(seconds * Double(sampleRate))
        left = Array(repeating: 0, count: count)
        right = Array(repeating: 0, count: count)
    }

    func add(at start: Int, _ value: Double, pan: Double) {
        guard start >= 0, start < count else { return }
        let p = max(-1, min(1, pan))
        let gainL = sqrt((1 - p) * 0.5)
        let gainR = sqrt((1 + p) * 0.5)
        left[start] += value * gainL
        right[start] += value * gainR
    }
}

// MARK: - Voices

func addPluck(_ bus: Bus, start: Double, midi: Double, duration: Double, gain: Double, pan: Double) {
    let f = midiToHz(midi)
    let n = Int(duration * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    for i in 0..<n {
        let t = Double(i) / Double(sampleRate)
        let env = exp(-t * 6.5) * (1 - exp(-t * 400))
        let phase = 2 * Double.pi * f * t
        let tone = sin(phase) + 0.32 * sin(2 * phase) + 0.14 * sin(3 * phase)
        bus.add(at: startIndex + i, tone * env * gain, pan: pan)
    }
}

func addBass(_ bus: Bus, start: Double, midi: Double, duration: Double, gain: Double) {
    let f = midiToHz(midi)
    let n = Int(duration * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    for i in 0..<n {
        let t = Double(i) / Double(sampleRate)
        let env = exp(-t * 2.2) * (1 - exp(-t * 220))
        let phase = 2 * Double.pi * f * t
        let tone = sin(phase) + 0.22 * sin(2 * phase)
        bus.add(at: startIndex + i, tone * env * gain, pan: 0)
    }
}

func addPad(_ bus: Bus, start: Double, notes: [Double], duration: Double, gain: Double) {
    let n = Int(duration * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    for (voice, midi) in notes.enumerated() {
        let f = midiToHz(midi)
        let pan = Double(voice) / Double(max(1, notes.count - 1)) * 1.2 - 0.6
        for detune in [-0.0016, 0.0016] {
            let ff = f * (1 + detune)
            for i in 0..<n {
                let t = Double(i) / Double(sampleRate)
                let attack = min(1, t / 0.9)
                let release = min(1, (duration - t) / 0.9)
                let env = attack * max(0, release)
                let phase = 2 * Double.pi * ff * t
                let tone = sin(phase) + 0.18 * sin(2 * phase) + 0.08 * sin(3 * phase)
                bus.add(at: startIndex + i, tone * env * gain * 0.5, pan: pan)
            }
        }
    }
}

func addKick(_ bus: Bus, start: Double, gain: Double) {
    let n = Int(0.30 * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    var phase = 0.0
    for i in 0..<n {
        let t = Double(i) / Double(sampleRate)
        let f = 46 + 88 * exp(-t * 28)
        phase += 2 * Double.pi * f / Double(sampleRate)
        let env = exp(-t * 9)
        bus.add(at: startIndex + i, sin(phase) * env * gain, pan: 0)
    }
}

func addNoiseHit(_ bus: Bus, start: Double, duration: Double, decay: Double, gain: Double, pan: Double, bright: Bool, rng: inout LCG) {
    let n = Int(duration * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    var previous: Double = 0
    for i in 0..<n {
        let t = Double(i) / Double(sampleRate)
        let raw = Double(rng.next())
        // A crude high-pass keeps hats and claps out of the bass range.
        let sample = bright ? raw - previous * 0.92 : raw * 0.55 + previous * 0.45
        previous = raw
        let env = exp(-t * decay)
        bus.add(at: startIndex + i, sample * env * gain, pan: pan)
    }
}

/// Marimba-ish tone: odd harmonics with a fast, woody decay.
func addMarimba(_ bus: Bus, start: Double, midi: Double, gain: Double, pan: Double) {
    let f = midiToHz(midi)
    let n = Int(0.55 * Double(sampleRate))
    let startIndex = Int(start * Double(sampleRate))
    for i in 0..<n {
        let t = Double(i) / Double(sampleRate)
        let env = exp(-t * 8) * (1 - exp(-t * 600))
        let phase = 2 * Double.pi * f * t
        let tone = sin(phase) + 0.4 * sin(4 * phase) + 0.16 * sin(9.2 * phase)
        bus.add(at: startIndex + i, tone * env * gain, pan: pan)
    }
}

// MARK: - Composition

struct Chord {
    let root: Double       // bass MIDI note
    let color: [Double]    // pad/arpeggio notes
}

let major = [0.0, 4.0, 7.0, 11.0]
let minor = [0.0, 3.0, 7.0, 10.0]

func chord(_ root: Double, quality: [Double]) -> Chord {
    Chord(root: root, color: quality.map { root + $0 + 12 })
}

func renderTrack(bpm: Double, bars: Int, chords: [Chord], style: Style) -> Bus {
    let beat = 60 / bpm
    let bar = beat * 4
    let seconds = Double(bars) * bar
    let bus = Bus(seconds: seconds)
    var rng = LCG(seed: style.seed)

    for barIndex in 0..<bars {
        let t0 = Double(barIndex) * bar
        let chord = chords[barIndex % chords.count]

        switch style.kind {
        case .pop:
            addPad(bus, start: t0, notes: chord.color.map { $0 + 12 }, duration: bar, gain: 0.05)
            // Bass on the beat, octave lift on the "and" of 3.
            addBass(bus, start: t0, midi: chord.root, duration: beat * 0.9, gain: 0.30)
            addBass(bus, start: t0 + beat * 2, midi: chord.root, duration: beat * 0.9, gain: 0.26)
            addBass(bus, start: t0 + beat * 3.5, midi: chord.root + 12, duration: beat * 0.4, gain: 0.18)
            // Pluck arpeggio in eighths.
            for step in 0..<8 {
                let note = chord.color[step % chord.color.count] + (step >= 4 ? 12 : 0)
                addPluck(bus, start: t0 + Double(step) * beat * 0.5, midi: note, duration: beat * 0.5, gain: 0.15, pan: step % 2 == 0 ? -0.35 : 0.35)
            }
            // Drums.
            addKick(bus, start: t0, gain: 0.55)
            addKick(bus, start: t0 + beat * 2, gain: 0.5)
            addNoiseHit(bus, start: t0 + beat, duration: 0.16, decay: 26, gain: 0.16, pan: 0.05, bright: false, rng: &rng)
            addNoiseHit(bus, start: t0 + beat * 3, duration: 0.16, decay: 26, gain: 0.16, pan: -0.05, bright: false, rng: &rng)
            for eighth in 0..<8 {
                addNoiseHit(bus, start: t0 + Double(eighth) * beat * 0.5, duration: 0.05, decay: 70, gain: eighth % 2 == 0 ? 0.05 : 0.035, pan: 0.35, bright: true, rng: &rng)
            }
        case .calm:
            addPad(bus, start: t0, notes: chord.color, duration: bar, gain: 0.075)
            addMarimba(bus, start: t0, midi: chord.color[0] + 12, gain: 0.14, pan: -0.25)
            addMarimba(bus, start: t0 + beat * 1.5, midi: chord.color[2] + 12, gain: 0.11, pan: 0.25)
            addMarimba(bus, start: t0 + beat * 2.5, midi: chord.color[1] + 12, gain: 0.10, pan: -0.1)
            addMarimba(bus, start: t0 + beat * 3.25, midi: chord.color[3] + 12, gain: 0.08, pan: 0.3)
            addBass(bus, start: t0, midi: chord.root, duration: bar * 0.95, gain: 0.16)
            addNoiseHit(bus, start: t0 + beat * 3.5, duration: 0.08, decay: 55, gain: 0.028, pan: 0.4, bright: true, rng: &rng)
        case .drive:
            addPad(bus, start: t0, notes: chord.color, duration: bar, gain: 0.04)
            // Pulsing eighth-note bass.
            for eighth in 0..<8 {
                addBass(bus, start: t0 + Double(eighth) * beat * 0.5, midi: chord.root, duration: beat * 0.42, gain: eighth % 2 == 0 ? 0.24 : 0.17)
            }
            // Stabs on off-beats.
            for step in [1, 3, 5, 7] {
                addPluck(bus, start: t0 + Double(step) * beat * 0.5, midi: chord.color[step % chord.color.count] + 12, duration: beat * 0.3, gain: 0.12, pan: step % 4 == 1 ? -0.3 : 0.3)
            }
            for beatIndex in 0..<4 {
                addKick(bus, start: t0 + Double(beatIndex) * beat, gain: 0.55)
            }
            addNoiseHit(bus, start: t0 + beat, duration: 0.18, decay: 24, gain: 0.15, pan: 0.05, bright: false, rng: &rng)
            addNoiseHit(bus, start: t0 + beat * 3, duration: 0.18, decay: 24, gain: 0.15, pan: -0.05, bright: false, rng: &rng)
            for sixteenth in 0..<16 {
                addNoiseHit(bus, start: t0 + Double(sixteenth) * beat * 0.25, duration: 0.04, decay: 80, gain: sixteenth % 4 == 2 ? 0.045 : 0.026, pan: 0.4, bright: true, rng: &rng)
            }
        }
    }
    return bus
}

struct Style {
    enum Kind { case pop, calm, drive }
    let kind: Kind
    let seed: UInt64
}

// MARK: - WAV output

func writeWAV(_ bus: Bus, to url: URL, peakDB: Double) throws {
    var peak = 0.0
    for i in 0..<bus.count {
        peak = max(peak, abs(bus.left[i]), abs(bus.right[i]))
    }
    guard peak > 0 else { throw NSError(domain: "bgm", code: 1, userInfo: [NSLocalizedDescriptionKey: "silent track"]) }
    let target = pow(10, peakDB / 20)
    let gain = target / peak

    var data = Data()
    let frames = bus.count
    let dataBytes = frames * 4
    func put<T: FixedWidthInteger>(_ value: T) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
    data.append(contentsOf: Array("RIFF".utf8))
    put(UInt32(36 + dataBytes))
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    put(UInt32(16))
    put(UInt16(1))              // PCM
    put(UInt16(2))              // stereo
    put(UInt32(sampleRate))
    put(UInt32(sampleRate * 4)) // byte rate
    put(UInt16(4))              // block align
    put(UInt16(16))             // bits
    data.append(contentsOf: Array("data".utf8))
    put(UInt32(dataBytes))
    for i in 0..<frames {
        let l = max(-1, min(1, bus.left[i] * gain))
        let r = max(-1, min(1, bus.right[i] * gain))
        put(Int16(l * 32767))
        put(Int16(r * 32767))
    }
    try data.write(to: url)
}

// MARK: - Main

let defaultDir = ("~/Library/Application Support/GadgetCut/music" as NSString).expandingTildeInPath
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultDir
try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let tracks: [(String, Double, Int, [Chord], Style, Double)] = [
    (
        "gadgetcut-upbeat-pop.wav",
        112, 16,
        [
            chord(48, quality: major),  // C
            chord(55, quality: major),  // G
            chord(57, quality: minor),  // Am
            chord(53, quality: major),  // F
        ],
        Style(kind: .pop, seed: 7),
        -3
    ),
    (
        "gadgetcut-calm-tech.wav",
        92, 16,
        [
            chord(45, quality: minor),  // Am
            chord(41, quality: major),  // F
            chord(48, quality: major),  // C
            chord(43, quality: major),  // G
        ],
        Style(kind: .calm, seed: 21),
        -3
    ),
    (
        "gadgetcut-drive-electro.wav",
        124, 16,
        [
            chord(41, quality: minor),  // Fm
            chord(44, quality: major),  // Ab
            chord(39, quality: major),  // Eb
            chord(43, quality: major),  // G
        ],
        Style(kind: .drive, seed: 33),
        -3
    ),
]

for (name, bpm, bars, chords, style, peak) in tracks {
    let bus = renderTrack(bpm: bpm, bars: bars, chords: chords, style: style)
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try writeWAV(bus, to: url, peakDB: peak)

    // Same sidecar format the app writes for downloaded tracks, so the
    // library can always show who made the track and under what license.
    let stem = url.deletingPathExtension().lastPathComponent
    let title = stem
        .replacingOccurrences(of: "gadgetcut-", with: "")
        .split(separator: "-")
        .map { $0.capitalized }
        .joined(separator: " ")
    let sidecar: [String: String] = [
        "title": title,
        "creator": "GadgetCut",
        "license": "CC0 1.0",
        "provider": "Synthesized locally"
    ]
    let json = try JSONSerialization.data(
        withJSONObject: sidecar,
        options: [.prettyPrinted, .sortedKeys]
    )
    try json.write(to: url.deletingPathExtension().appendingPathExtension("json"))

    let seconds = Double(bus.count) / Double(sampleRate)
    print(String(format: "✓ %@ · %.1fs · %.2f MB", name, seconds, Double(bus.count * 4 + 44) / 1_048_576))
}
