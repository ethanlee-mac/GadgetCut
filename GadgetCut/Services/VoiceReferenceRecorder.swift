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
            // A recording that is too short never reaches the copy below, so the
            // temporary capture would stay behind in the profile folder.
            try? FileManager.default.removeItem(at: temporaryURL)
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

// MARK: - VoiceReferenceImporter

/// Imports a user-chosen sample (WAV, MP3, M4A, AIFF, CAF, FLAC) and rewrites it
/// as the same 24 kHz mono 16-bit WAV the recorder produces. Keeping one output
/// format means the TTS sidecar never has to guess how a reference was made.
enum VoiceReferenceImporter {
    static let allowedExtensions: Set<String> = [
        "wav", "mp3", "m4a", "m4b", "aiff", "aif", "caf", "flac"
    ]
    static let minimumDuration: TimeInterval = VoiceReferenceStore.minimumDuration
    static let maximumDuration: TimeInterval = 20
    static let outputSampleRate: Double = 24_000

    /// Checks the extension and duration before any decoding happens, so a
    /// long file or a wrong pick fails fast with a readable message. Passing a
    /// `trimTo` limit accepts longer files because only the head is imported.
    @discardableResult
    static func validate(_ url: URL, trimTo: TimeInterval? = nil) throws -> TimeInterval {
        let ext = url.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            throw AppError(.audio, 10, messageKey: "error.audio.referenceFormat", detail: "unsupported extension \(ext)")
        }
        guard let duration = TTSService.duration(of: url), duration > 0 else {
            throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: "cannot read duration")
        }
        guard duration >= minimumDuration else {
            throw AppError(
                .audio, 7,
                messageKey: "error.audio.referenceTooShort",
                detail: "sample shorter than \(Int(minimumDuration))s"
            )
        }
        if let trimTo, trimTo > 0 {
            // A long sample is cut to `trimTo`, so only the lower bound matters.
        } else if duration > maximumDuration {
            throw AppError(
                .audio, 9,
                messageKey: "error.audio.referenceTooLong",
                detail: "sample longer than \(Int(maximumDuration))s"
            )
        }
        return duration
    }

    /// Decodes the source with AVFoundation (MP3 included), converts it to the
    /// recorder's format, then hands it to `VoiceReferenceStore.promote` so the
    /// app-owned ref.wav/ref.txt pair stays the single source of truth.
    @discardableResult
    static func importSample(
        from source: URL,
        audioDestination: URL,
        textDestination: URL,
        script: String,
        trimTo: TimeInterval? = nil
    ) throws -> TimeInterval {
        try validate(source, trimTo: trimTo)

        let manager = FileManager.default
        let directory = audioDestination.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".import-\(UUID().uuidString).wav")
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)

            let input = try AVAudioFile(forReading: source)
            let inputFormat = input.processingFormat
            var frameCount = input.length
            if let trimTo, trimTo > 0 {
                let limit = AVAudioFramePosition((trimTo * inputFormat.sampleRate).rounded())
                frameCount = min(frameCount, limit)
            }
            frameCount = min(frameCount, AVAudioFramePosition(UInt32.max - 1))
            let frameCapacity = AVAudioFrameCount(frameCount)
            guard frameCapacity > 0,
                  let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frameCapacity) else {
                throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: "empty input buffer")
            }
            try input.read(into: inputBuffer, frameCount: frameCapacity)

            guard let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: outputSampleRate,
                channels: 1,
                interleaved: true
            ), let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
                throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: "cannot create converter")
            }

            let ratio = outputFormat.sampleRate / inputFormat.sampleRate
            let capacity = AVAudioFrameCount((Double(inputBuffer.frameLength) * ratio).rounded(.up)) + 1024
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
                throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: "empty output buffer")
            }

            var conversionError: NSError?
            var suppliedInput = false
            converter.convert(to: outputBuffer, error: &conversionError) { _, status in
                if suppliedInput {
                    status.pointee = .endOfStream
                    return nil
                }
                suppliedInput = true
                status.pointee = .haveData
                return inputBuffer
            }
            if let conversionError {
                throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: conversionError.localizedDescription)
            }

            // The writer must be closed before `promote` reads the file back:
            // AVAudioFile only finalizes the WAV header (including the frame
            // count) when it deallocates, so reading it while this local is
            // still alive reports a 0-second file and fails the 3s check.
            try writeWav(outputBuffer, to: temporary)

            return try VoiceReferenceStore.promote(
                temporaryURL: temporary,
                audioDestination: audioDestination,
                textDestination: textDestination,
                script: script
            )
        } catch let error as AppError {
            discardFailedImport(directory: directory, audioDestination: audioDestination, temporary: temporary)
            throw error
        } catch {
            discardFailedImport(directory: directory, audioDestination: audioDestination, temporary: temporary)
            throw AppError(.audio, 11, messageKey: "error.audio.referenceImport", detail: error.localizedDescription)
        }
    }

    /// `voices/{new-uuid}` only exists for this import attempt, so a failed run
    /// must not leave an empty folder behind for a profile that was never added.
    private static func discardFailedImport(directory: URL, audioDestination: URL, temporary: URL) {
        let manager = FileManager.default
        try? manager.removeItem(at: temporary)
        guard !manager.fileExists(atPath: audioDestination.path) else { return }
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        try? manager.removeItem(at: directory)
    }

    /// Writes a 24 kHz mono 16-bit WAV in a separate scope so the writer is
    /// closed (and the header finalized) when this returns.
    private static func writeWav(_ buffer: AVAudioPCMBuffer, to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: outputSampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )
        try output.write(from: buffer)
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

    /// Drops any leftover success/error state so the settings pane reflects the
    /// reference that is actually on disk (for example right after an import).
    func clearOutcome() {
        lastRecording = nil
        lastError = nil
        permissionDenied = false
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
            try? FileManager.default.removeItem(at: pending.temporaryURL)
            lastError = error
            DebugLogger.shared.error("Voice", "\(error.code) reference save failed: \(error.detail)")
        } catch {
            try? FileManager.default.removeItem(at: pending.temporaryURL)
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
