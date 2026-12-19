import AVFoundation
import XCTest
@testable import GadgetCut

final class TransitionSFXTests: XCTestCase {
    // MARK: Defaults

    func testDefaultsAreOff() throws {
        let settings = TransitionSFXSettings()
        XCTAssertEqual(settings.style, .none)
        XCTAssertFalse(settings.isEnabled)
        XCTAssertFalse(settings.beatSnap)
        XCTAssertNil(settings.customPath)
        XCTAssertEqual(settings.volumeDB, -18)
        XCTAssertEqual(settings.intensity, 0.6, accuracy: 0.0001)

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(TransitionSFXSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }

    func testClampedAccessors() {
        var settings = TransitionSFXSettings(style: .pop, customPath: nil, volumeDB: -80, intensity: 9)
        XCTAssertEqual(settings.clampedVolumeDB, -40)
        XCTAssertEqual(settings.clampedIntensity, 1)

        settings.volumeDB = 3
        settings.intensity = -2
        XCTAssertEqual(settings.clampedVolumeDB, -6)
        XCTAssertEqual(settings.clampedIntensity, 0.1)
    }

    func testProjectWithoutSFXDecodes() throws {
        let scene = Scene(productID: nil, kind: .hook, text: "Hook", keyword: nil, mediaID: nil, duration: 2)
        let project = Project(title: "Legacy", products: [], scenes: [scene])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(project)) as? [String: Any])
        object.removeValue(forKey: "sfx")
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertNil(decoded.sfx)
    }

    // MARK: Synth

    func testSynthesizedStylesProduceSamples() {
        for style in [SFXStyle.whoosh, .pop, .click] {
            let settings = TransitionSFXSettings(style: style, customPath: nil, volumeDB: -18, intensity: 0.7)
            let samples = TransitionSFX.samples(settings: settings, sampleRate: 48_000)
            XCTAssertFalse(samples.isEmpty, "\(style.rawValue) should synthesize samples")
            XCTAssertTrue(samples.allSatisfy { $0.isFinite }, "\(style.rawValue) must stay finite")
            XCTAssertGreaterThan(samples.reduce(Float(0)) { max($0, abs($1)) }, 0.1)
        }
    }

    func testNoneStyleStaysSilentAndDurationsOrder() {
        let none = TransitionSFXSettings(style: .none, customPath: nil, volumeDB: -18, intensity: 0.6)
        XCTAssertTrue(TransitionSFX.samples(settings: none, sampleRate: 48_000).isEmpty)

        let whoosh = TransitionSFX.duration(style: .whoosh, intensity: 0.6)
        let pop = TransitionSFX.duration(style: .pop, intensity: 0.6)
        let click = TransitionSFX.duration(style: .click, intensity: 0.6)
        XCTAssertGreaterThan(whoosh, pop)
        XCTAssertGreaterThan(pop, click)
        XCTAssertGreaterThan(click, 0)
    }

    func testMissingCustomFileFallsBackToSynth() {
        let settings = TransitionSFXSettings(
            style: .pop,
            customPath: "/nonexistent/gadgetcut-sfx.wav",
            volumeDB: -18,
            intensity: 0.6
        )
        let samples = TransitionSFX.samples(settings: settings, sampleRate: 48_000)
        XCTAssertFalse(samples.isEmpty)

        var disabled = settings
        disabled.style = .none
        XCTAssertTrue(TransitionSFX.samples(settings: disabled, sampleRate: 48_000).isEmpty)
    }

    func testWhooshLeadsAndOthersLandOnCut() {
        XCTAssertGreaterThan(TransitionSFX.leadIn(for: .whoosh), 0)
        XCTAssertEqual(TransitionSFX.leadIn(for: .pop), 0)
        XCTAssertEqual(TransitionSFX.leadIn(for: .click), 0)
    }

    // MARK: Beat snap

    func testSnapMovesCutsOntoOnsets() {
        let durations = [2.0, 2.0, 2.0]
        let minimums = [1.0, 1.0, 1.0]
        let onsets = [2.1, 4.3]
        let snapped = BeatAnalyzer.snap(durations: durations, minimums: minimums, onsets: onsets)
        XCTAssertEqual(snapped[0], 2.1, accuracy: 0.0001)
        let secondBoundary = snapped[0] + snapped[1]
        XCTAssertEqual(secondBoundary, 4.3, accuracy: 0.0001)
        XCTAssertEqual(snapped[2], 2.0, accuracy: 0.0001)
    }

    func testSnapNeverCutsNarrationTail() {
        // The nearest onset would shorten the scene below its narration
        // minimum, so the cut must stay where the narration ends.
        let snapped = BeatAnalyzer.snap(
            durations: [2.0, 2.0],
            minimums: [2.1, 1.0],
            onsets: [1.9]
        )
        XCTAssertEqual(snapped, [2.0, 2.0])
    }

    func testSnapIgnoresDistantOnsets() {
        let snapped = BeatAnalyzer.snap(
            durations: [2.0, 2.0],
            minimums: [1.0, 1.0],
            onsets: [2.9]
        )
        XCTAssertEqual(snapped, [2.0, 2.0])
    }

    func testOnsetDetectionFindsBursts() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gadgetcut-onset-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        let sampleRate = 48_000.0
        let seconds = 3.6
        let frameCount = Int(sampleRate * seconds)
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)))
        buffer.frameLength = AVAudioFrameCount(frameCount)
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])

        let burstStarts = [0.5, 1.5, 2.5]
        for frame in 0..<frameCount {
            let time = Double(frame) / sampleRate
            var value: Float = 0
            for start in burstStarts where time >= start && time < start + 0.12 {
                value = 0.6 * Float(sin(2 * .pi * 440 * (time - start)))
            }
            channel[frame] = value
        }
        try file.write(from: buffer)
        try file.close()

        let onsets = BeatAnalyzer.onsets(in: url)
        XCTAssertGreaterThanOrEqual(onsets.count, burstStarts.count)
        for expected in burstStarts {
            XCTAssertTrue(
                onsets.contains { abs($0 - expected) <= 0.08 },
                "No onset near \(expected)s: \(onsets)"
            )
        }
    }
}
