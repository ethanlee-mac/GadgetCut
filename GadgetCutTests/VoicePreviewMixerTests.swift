import AVFoundation
import XCTest
@testable import GadgetCut

final class VoicePreviewMixerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gadgetcut-voice-preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func scene(_ text: String, duration: Double) -> Scene {
        Scene(kind: .feature, text: text, keyword: nil, mediaID: nil, duration: duration)
    }

    /// Constant-amplitude mono tone so placement, fade and cut are measurable
    /// without loading real speech.
    private func makeTone(duration: Double, amplitude: Float = 0.5, name: String) throws -> URL {
        let sampleRate = 48_000.0
        let frames = Int(duration * sampleRate)
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ))
        let url = directory.appendingPathComponent("\(name).wav")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<frames {
            channel[frame] = amplitude
        }
        try file.write(from: buffer)
        return url
    }

    private func readMix(_ url: URL) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: url)
        let frames = Int(file.length)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(frames)
        ))
        try file.read(into: buffer)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        return (0..<Int(file.processingFormat.channelCount)).map { channel in
            Array(UnsafeBufferPointer(start: channels[channel], count: frames))
        }
    }

    func testPlacesVoiceAfterSceneStartAndCutsAtSceneEnd() throws {
        let scenes = [scene("첫 장면", duration: 1.0), scene("둘째 장면", duration: 1.0)]
        let timeline = TimelineBuilder.build(scenes: scenes)
        let first = timeline.scenes[0]
        let second = timeline.scenes[1]

        let clips: [UUID: URL] = [
            first.scene.id: try makeTone(duration: 3.0, name: "overrun"),
            second.scene.id: try makeTone(duration: 0.2, name: "short"),
        ]
        let output = directory.appendingPathComponent("mix.wav")

        XCTAssertEqual(try VoicePreviewMixer.render(timeline: timeline, clips: clips, to: output), 2)
        let channels = try readMix(output)
        XCTAssertEqual(channels.count, 2)

        let rate = 48_000.0
        func sample(_ seconds: Double) -> Float {
            channels[0][Int((seconds * rate).rounded())]
        }

        // 80 ms of air, then speech at full level (past the 8 ms ramp-in).
        XCTAssertEqual(sample(first.start + 0.001), 0, accuracy: 0.0001)
        XCTAssertEqual(sample(first.start + 0.08 + 0.025), 0.5, accuracy: 0.01)
        // The 3 s clip is cut at the 1 s scene boundary with an 8 ms fade.
        XCTAssertLessThan(abs(sample(first.end - 0.00002)), 0.01)
        XCTAssertEqual(sample(first.end + 0.02), 0, accuracy: 0.0001)
        // Second scene starts its own offset, unaffected by the overrun.
        XCTAssertEqual(sample(second.start + 0.08 + 0.025), 0.5, accuracy: 0.01)
        // The short clip ends and the rest of the scene stays silent.
        XCTAssertEqual(sample(second.start + 0.5), 0, accuracy: 0.0001)
    }

    func testSkipsScenesWithoutAudioAndReturnsZero() throws {
        let timeline = TimelineBuilder.build(scenes: [scene("무음", duration: 2.0)])
        let output = directory.appendingPathComponent("empty.wav")

        XCTAssertEqual(try VoicePreviewMixer.render(timeline: timeline, clips: [:], to: output), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testTrackKeyChangesWithTextAndDuration() throws {
        let configuration = TTSService.Configuration(
            modelPath: "",
            venvPath: "",
            refAudioPath: "",
            refTextPath: "",
            language: "ko",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
        let tts = TTSService()
        let baseScenes = [scene("하나", duration: 2.0)]
        let base = TimelineBuilder.build(scenes: baseScenes)
        let same = TimelineBuilder.build(scenes: baseScenes)
        let edited = TimelineBuilder.build(scenes: [scene("하나!", duration: 2.0)])
        let longer = TimelineBuilder.build(scenes: [scene("하나", duration: 3.0)])

        let key = VoicePreviewMixer.trackKey(timeline: base, configuration: configuration, tts: tts)
        XCTAssertEqual(key, VoicePreviewMixer.trackKey(timeline: same, configuration: configuration, tts: tts))
        XCTAssertNotEqual(key, VoicePreviewMixer.trackKey(timeline: edited, configuration: configuration, tts: tts))
        XCTAssertNotEqual(key, VoicePreviewMixer.trackKey(timeline: longer, configuration: configuration, tts: tts))
    }
}
