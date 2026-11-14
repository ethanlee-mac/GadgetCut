import AVFoundation
import Combine
import Foundation

// MARK: - VoiceReferenceStore

/// File-level part of reference recording, separated from the microphone so it
/// can be unit tested without a real input device.
enum VoiceReferenceStore {
    static let minimumDuration: TimeInterval = 3

    @discardableResult
    static func promote(
        temporaryURL: URL,
        audioDestination: URL,
        textDestination: URL,
        script: String
    ) throws -> TimeInterval {
        guard let duration = TTSService.duration(of: temporaryURL),
              duration >= minimumDuration else {
            throw AppError(
                .audio, 7,
                messageKey: "error.audio.referenceTooShort",
                detail: "recording shorter than \(Int(minimumDuration))s"
            )
        }
        let manager = FileManager.default
        do {
            try manager.createDirectory(
                at: audioDestination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try manager.createDirectory(
                at: textDestination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if manager.fileExists(atPath: audioDestination.path) {
                _ = try manager.replaceItemAt(audioDestination, withItemAt: temporaryURL)
            } else {
                try manager.moveItem(at: temporaryURL, to: audioDestination)
            }
            try script.write(to: textDestination, atomically: true, encoding: .utf8)
            return duration
        } catch {
            try? manager.removeItem(at: temporaryURL)
            throw AppError(.audio, 3, messageKey: "error.audio.referenceSave", detail: error.localizedDescription)
        }
    }
}

// MARK: - VoiceReferenceRecorder

/// Records a short voice reference and plays it back. All processing stays on
/// this Mac; the file is the same `ref.wav` the TTS sidecar already uses.
@MainActor
final class VoiceReferenceRecorder: NSObject, ObservableObject {
    static let maximumDuration: TimeInterval = 20

    struct RecordedReference: Equatable {
        let url: URL
        let duration: TimeInterval
    }

    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var level: Double = 0
    @Published private(set) var lastRecording: RecordedReference?
    @Published private(set) var isPlaying = false
    @Published private(set) var lastError: AppError?
    @Published private(set) var permissionDenied = false

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var startedAt: Date?
    private var pending: Pending?

    private struct Pending {
        let temporaryURL: URL
        let audioDestination: URL
        let textDestination: URL
        let script: String
    }

    var elapsedText: String {
        String(format: "%.1fs", elapsed)
    }

    func start(script: String, audioDestination: URL, textDestination: URL) async throws {
        guard !isRecording else { return }
        stopPlayback()
        lastError = nil
        lastRecording = nil

        let granted = await requestMicrophoneAccess()
        guard granted else {
            permissionDenied = true
            throw AppError(.perm, 2, messageKey: "error.audio.microphone", detail: "microphone permission denied")
        }
        permissionDenied = false

        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError(.audio, 4, messageKey: "error.audio.referenceScript", detail: "empty reference script")
        }

        let manager = FileManager.default
        do {
            try manager.createDirectory(
                at: audioDestination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } catch {
            throw AppError(.audio, 3, messageKey: "error.audio.referenceSave", detail: error.localizedDescription)
        }

        let temporary = audioDestination.deletingLastPathComponent()
            .appendingPathComponent(".recording-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 24_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        do {
            let recorder = try AVAudioRecorder(url: temporary, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(),
                  recorder.record(forDuration: Self.maximumDuration) else {
                throw AppError(.audio, 6, messageKey: "error.audio.recording", detail: "recorder did not start")
            }
            self.recorder = recorder
            self.pending = Pending(
                temporaryURL: temporary,
                audioDestination: audioDestination,
                textDestination: textDestination,
                script: trimmed
            )
            isRecording = true
            startedAt = Date()
            elapsed = 0
            level = 0
            startMetering()
            DebugLogger.shared.info("Voice", "reference recording started · max \(Int(Self.maximumDuration))s")
        } catch let error as AppError {
            try? manager.removeItem(at: temporary)
            throw error
        } catch {
            try? manager.removeItem(at: temporary)
            throw AppError(.audio, 6, messageKey: "error.audio.recording", detail: error.localizedDescription)
        }
    }

    func stop() {
        guard isRecording else { return }
        recorder?.stop()
    }

    func play(url: URL) {
        stopPlayback()
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastError = AppError(.audio, 8, messageKey: "error.audio.referenceMissing", detail: url.path)
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            guard player.play() else {
                throw AppError(.audio, 5, messageKey: "error.audio.referencePlayback", detail: "player refused to start")
            }
            self.player = player
            isPlaying = true
            lastError = nil
        } catch let error as AppError {
            lastError = error
            DebugLogger.shared.error("Voice", "\(error.code) reference playback failed: \(error.detail)")
        } catch {
            lastError = AppError(.audio, 5, messageKey: "error.audio.referencePlayback", detail: error.localizedDescription)
            DebugLogger.shared.error("Voice", "reference playback failed: \(error.localizedDescription)")
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    func clearError() {
        lastError = nil
    }

    // MARK: Private

    private func requestMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        default:
            return false
        }
    }

    private func startMetering() {
        meterTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        meterTimer = timer
    }

    private func tick() {
        guard isRecording, let startedAt else { return }
        elapsed = min(Date().timeIntervalSince(startedAt), Self.maximumDuration)
        guard let recorder else { return }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)
        level = max(0, min(1, (Double(power) + 50) / 50))
    }

    private func finishRecording(success: Bool) {
        meterTimer?.invalidate()
        meterTimer = nil
        isRecording = false
        elapsed = min(elapsed, Self.maximumDuration)
        level = 0
        startedAt = nil
        guard let pending else { return }
        self.recorder = nil
        self.pending = nil

        guard success else {
            try? FileManager.default.removeItem(at: pending.temporaryURL)
            lastError = AppError(.audio, 6, messageKey: "error.audio.recording", detail: "recorder finished unsuccessfully")
            DebugLogger.shared.error("Voice", "reference recording failed")
            return
        }

        do {
            let duration = try VoiceReferenceStore.promote(
                temporaryURL: pending.temporaryURL,
                audioDestination: pending.audioDestination,
                textDestination: pending.textDestination,
                script: pending.script
            )
            let reference = RecordedReference(url: pending.audioDestination, duration: duration)
            lastRecording = reference
            lastError = nil
            DebugLogger.shared.info("Voice", String(format: "reference saved · %.2fs · %@", duration, pending.audioDestination.path))
            play(url: reference.url)
        } catch let error as AppError {
            lastError = error
            DebugLogger.shared.error("Voice", "\(error.code) reference save failed: \(error.detail)")
        } catch {
            lastError = AppError(.audio, 3, messageKey: "error.audio.referenceSave", detail: error.localizedDescription)
            DebugLogger.shared.error("Voice", "reference save failed: \(error.localizedDescription)")
        }
    }

    nonisolated static func microphoneSettingsURL() -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }
}

// MARK: - Delegates

extension VoiceReferenceRecorder: AVAudioRecorderDelegate {
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.finishRecording(success: flag)
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor [weak self] in
            self?.finishRecording(success: false)
        }
    }
}

extension VoiceReferenceRecorder: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.lastError = AppError(.audio, 5, messageKey: "error.audio.referencePlayback", detail: error?.localizedDescription ?? "")
        }
    }
}
