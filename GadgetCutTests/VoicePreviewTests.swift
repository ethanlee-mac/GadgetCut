import AVFoundation
import XCTest
@testable import GadgetCut

/// A stop/dismiss while a voice preview is synthesizing must win over the
/// late result, so a dismissed audition never starts playing afterwards.
@MainActor
final class VoicePreviewTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutVoicePreview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeWAV() throws -> URL {
        let url = directory.appendingPathComponent("preview-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 1,
            interleaved: false
        ))
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_410))
        buffer.frameLength = 4_410
        try file.write(from: buffer)
        return url
    }

    private func makeModel(previewSynthesize: @escaping AppModel.PreviewSynthesizer) -> AppModel {
        AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: directory.appendingPathComponent("autosave", isDirectory: true)),
            previewSynthesize: previewSynthesize
        )
    }

    func testStopDuringSynthesisPreventsPlayback() async throws {
        let wav = try makeWAV()
        let gate = AsyncGate()
        let model = makeModel { _, _ in
            gate.markStarted()
            await gate.waitForRelease()
            return TTSService.Result(url: wav, duration: 0.1, engine: .system, usedFallback: true)
        }

        let task = Task { try await model.synthesizeVoicePreview(text: "안녕하세요") }
        await gate.waitUntilStarted()
        model.stopVoicePreview()
        gate.open()
        _ = try await task.value

        XCTAssertNil(model.voicePreviewSound)
    }

    func testSynthesisWithoutStopStartsPlayback() async throws {
        let wav = try makeWAV()
        let model = makeModel { _, _ in
            TTSService.Result(url: wav, duration: 0.1, engine: .system, usedFallback: true)
        }

        _ = try await model.synthesizeVoicePreview(text: "안녕하세요")

        XCTAssertNotNil(model.voicePreviewSound)
        model.stopVoicePreview()
        XCTAssertNil(model.voicePreviewSound)
    }
}
