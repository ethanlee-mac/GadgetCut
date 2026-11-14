import AVFoundation
import XCTest
@testable import GadgetCut

final class VoiceReferenceStoreTests: XCTestCase {
    private var root: URL!
    private let manager = FileManager.default

    override func setUpWithError() throws {
        root = manager.temporaryDirectory
            .appendingPathComponent("GadgetCutVoiceReferenceTests-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? manager.removeItem(at: root)
    }

    func testPromoteMovesUsableRecordingAndWritesScript() throws {
        let temporary = try makeWav(named: "take.wav", seconds: 4.5)
        let audio = root.appendingPathComponent("voice-ref/ref.wav")
        let text = root.appendingPathComponent("voice-ref/ref.txt")

        let duration = try VoiceReferenceStore.promote(
            temporaryURL: temporary,
            audioDestination: audio,
            textDestination: text,
            script: "안녕하세요. 레퍼런스 테스트입니다."
        )

        XCTAssertEqual(duration, 4.5, accuracy: 0.05)
        XCTAssertTrue(manager.fileExists(atPath: audio.path))
        XCTAssertFalse(manager.fileExists(atPath: temporary.path))
        XCTAssertEqual(
            try String(contentsOf: text, encoding: .utf8),
            "안녕하세요. 레퍼런스 테스트입니다."
        )
    }

    func testPromoteRejectsRecordingShorterThanMinimum() throws {
        let temporary = try makeWav(named: "short.wav", seconds: 1.0)
        let audio = root.appendingPathComponent("ref.wav")
        let text = root.appendingPathComponent("ref.txt")

        XCTAssertThrowsError(
            try VoiceReferenceStore.promote(
                temporaryURL: temporary,
                audioDestination: audio,
                textDestination: text,
                script: "짧은 녹음"
            )
        ) { error in
            XCTAssertEqual((error as? AppError)?.code, "E-MAC-AUDIO-0007")
        }
        XCTAssertFalse(manager.fileExists(atPath: audio.path))
    }

    func testPromoteReplacesExistingReference() throws {
        let audio = root.appendingPathComponent("ref.wav")
        let text = root.appendingPathComponent("ref.txt")
        let first = try makeWav(named: "first.wav", seconds: 3.5)
        _ = try VoiceReferenceStore.promote(
            temporaryURL: first,
            audioDestination: audio,
            textDestination: text,
            script: "첫 번째"
        )

        let second = try makeWav(named: "second.wav", seconds: 5.0)
        let duration = try VoiceReferenceStore.promote(
            temporaryURL: second,
            audioDestination: audio,
            textDestination: text,
            script: "두 번째"
        )

        XCTAssertEqual(duration, 5.0, accuracy: 0.05)
        XCTAssertEqual(try String(contentsOf: text, encoding: .utf8), "두 번째")
        XCTAssertEqual(TTSService.duration(of: audio) ?? 0, 5.0, accuracy: 0.05)
    }

    // MARK: Fixtures

    private func makeWav(named name: String, seconds: Double) throws -> URL {
        let url = root.appendingPathComponent(name)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1) else {
            throw XCTSkip("Could not create a 24 kHz test format.")
        }
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let frames = AVAudioFrameCount(format.sampleRate * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw XCTSkip("Could not allocate a test buffer.")
        }
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }
}
