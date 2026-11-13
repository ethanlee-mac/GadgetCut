import AVFoundation
import CryptoKit
import Foundation

// MARK: - TTSService

/// Sentence-level voice synthesis with a deterministic disk cache.
///
/// Order of preference:
/// 1. Cached WAV for the same text + voice configuration.
/// 2. Local Qwen3-TTS sidecar (`tts.py`, app-owned venv + read-only model).
/// 3. macOS `say` fallback, only when the user allowed it. Every fallback is
///    logged as WARN and reported to the caller so the UI can say which voice
///    actually rendered.
actor TTSService {
    enum Engine: String {
        case qwen
        case system
    }

    struct Configuration {
        var modelPath: String
        var venvPath: String
        var refAudioPath: String
        var refTextPath: String
        var language: String
        var speed: Double
        var applyDictionary: Bool
        var allowFallback: Bool
    }

    struct Result {
        let url: URL
        let duration: Double
        let engine: Engine
        let usedFallback: Bool
    }

    /// What the UI should show before synthesis runs. The model path is the one
    /// actually resolved (including the GadgetMaker fallback), not merely the
    /// path typed into Settings.
    struct SetupReport {
        var configuredModelPath: String
        var resolvedModelPath: String?
        var pythonPath: String?
        var scriptPath: String?
        var refAudioPath: String
        var refTextPath: String
        var refAudioExists: Bool
        var refTextExists: Bool

        var isReady: Bool {
            resolvedModelPath != nil && pythonPath != nil && scriptPath != nil && refAudioExists && refTextExists
        }

        var usesFallbackModel: Bool {
            guard let resolvedModelPath else { return false }
            return resolvedModelPath != configuredModelPath
        }

        var missingKeys: [String] {
            var keys: [String] = []
            if resolvedModelPath == nil { keys.append("model") }
            if pythonPath == nil { keys.append("venv") }
            if scriptPath == nil { keys.append("script") }
            if !refAudioExists { keys.append("refAudio") }
            if !refTextExists { keys.append("refText") }
            return keys
        }
    }

    private var client: TTSClient?
    private var clientKey = ""
    private var firstRequest = true
    private var loggedFallback = false
    private var systemVoice: String?
    private var systemVoiceChecked = false

    private let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GadgetCut/tts/cache", isDirectory: true)
    }()

    // MARK: Public

    func synthesize(text: String, configuration: Configuration) async throws -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "empty sentence")
        }
        let spoken = configuration.applyDictionary ? PronunciationDictionary.apply(trimmed) : trimmed
        try prepareCacheDirectory()

        let cacheKey = self.cacheKey(text: spoken, configuration: configuration)
        let cacheURL = cacheDirectory.appendingPathComponent("\(cacheKey).wav")
        if FileManager.default.fileExists(atPath: cacheURL.path),
           let duration = Self.duration(of: cacheURL), duration > 0.05 {
            DebugLogger.shared.cache("TTS", "hit \(cacheURL.lastPathComponent) · \(String(format: "%.2f", duration))s")
            return Result(url: cacheURL, duration: duration, engine: engine(for: cacheKey), usedFallback: cacheKey.hasPrefix("say-"))
        }

        if let model = resolveModel(configured: configuration.modelPath),
           let python = resolvePython(configured: configuration.venvPath),
           let script = sidecarScript(),
           FileManager.default.fileExists(atPath: configuration.refAudioPath),
           FileManager.default.fileExists(atPath: configuration.refTextPath) {
            do {
                let result = try await synthesizeWithQwen(
                    text: spoken,
                    model: model,
                    python: python,
                    script: script,
                    configuration: configuration,
                    destination: cacheURL
                )
                return result
            } catch {
                DebugLogger.shared.warn("TTS", "Qwen failed: \(error.localizedDescription)")
                await stopClient()
            }
        } else {
            DebugLogger.shared.warn("TTS", "Qwen unavailable · model/venv/reference incomplete")
        }

        guard configuration.allowFallback else {
            throw AppError(.model, 1, messageKey: "error.model.tts", detail: "voice setup incomplete and fallback disabled")
        }
        let fallback = try synthesizeWithSystemVoice(
            text: spoken,
            speed: configuration.speed,
            destination: cacheURL,
            allowDictionary: false
        )
        if !loggedFallback {
            loggedFallback = true
            DebugLogger.shared.warn("TTS", "using macOS say fallback · \(fallback.durationText)")
        }
        return Result(url: cacheURL, duration: fallback.duration, engine: .system, usedFallback: true)
    }

    func shutdown() async {
        await stopClient()
    }

    nonisolated func setupReport(configuration: Configuration) -> SetupReport {
        SetupReport(
            configuredModelPath: configuration.modelPath,
            resolvedModelPath: resolveModel(configured: configuration.modelPath),
            pythonPath: resolvePython(configured: configuration.venvPath),
            scriptPath: sidecarScript(),
            refAudioPath: configuration.refAudioPath,
            refTextPath: configuration.refTextPath,
            refAudioExists: FileManager.default.fileExists(atPath: configuration.refAudioPath),
            refTextExists: FileManager.default.fileExists(atPath: configuration.refTextPath)
        )
    }

    // MARK: Qwen

    private func synthesizeWithQwen(
        text: String,
        model: String,
        python: String,
        script: String,
        configuration: Configuration,
        destination: URL
    ) async throws -> Result {
        let key = "\(python)|\(script)|\(model)|\(configuration.refAudioPath)"
        if client == nil || clientKey != key {
            await stopClient()
            let newClient = TTSClient()
            try await newClient.start(python: python, script: script)
            client = newClient
            clientKey = key
            firstRequest = true
        }
        guard let client else {
            throw TTSClient.ClientError.launch("no client")
        }
        let temporary = cacheDirectory.appendingPathComponent("tmp-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let started = Date()
        let response = try await client.synthesize(
            text: text,
            model: model,
            out: temporary,
            language: configuration.language,
            refAudio: configuration.refAudioPath,
            refText: configuration.refTextPath,
            timeout: firstRequest ? 300 : 120
        )
        firstRequest = false
        guard response.ok, FileManager.default.fileExists(atPath: temporary.path) else {
            throw TTSClient.ClientError.badResponse(response.error ?? "missing output")
        }
        let duration = try Self.convertToStandardWav(source: temporary, destination: destination)
        let wall = Date().timeIntervalSince(started)
        let rtf = wall / max(duration, 0.001)
        DebugLogger.shared.perf("TTS", String(format: "qwen %.2fs audio in %.2fs · RTF %.3f", duration, wall, rtf))
        if rtf > 1.0 {
            DebugLogger.shared.warn("TTS", String(format: "RTF %.2f above the 1.0 ceiling", rtf))
        }
        return Result(url: destination, duration: duration, engine: .qwen, usedFallback: false)
    }

    private func stopClient() async {
        if let client {
            await client.stop()
        }
        client = nil
        clientKey = ""
        firstRequest = true
    }

    // MARK: System voice

    private struct FallbackResult {
        let duration: Double
        var durationText: String { String(format: "%.2fs", duration) }
    }

    private func synthesizeWithSystemVoice(
        text: String,
        speed: Double,
        destination: URL,
        allowDictionary: Bool
    ) throws -> FallbackResult {
        _ = allowDictionary
        let temporary = cacheDirectory.appendingPathComponent("tmp-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        var arguments: [String] = []
        if let voice = koreanVoice() {
            arguments += ["-v", voice]
        }
        let rate = Int((178 * max(speed, 0.5)).rounded())
        arguments += ["-r", "\(rate)", "-o", temporary.path, text]
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              FileManager.default.fileExists(atPath: temporary.path) else {
            let message = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "say failed: \(message.suffix(300))")
        }
        let duration = try Self.convertToStandardWav(source: temporary, destination: destination)
        return FallbackResult(duration: duration)
    }

    private func koreanVoice() -> String? {
        if systemVoiceChecked { return systemVoice }
        systemVoiceChecked = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        process.arguments = ["-v", "?"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            for line in text.split(separator: "\n") where line.contains("ko_KR") {
                let name = line.split(separator: " ").first.map(String.init)
                if let name, !name.isEmpty {
                    systemVoice = name
                    return name
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    // MARK: Paths

    private func prepareCacheDirectory() throws {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        } catch {
            throw AppError(.cache, 1, messageKey: "error.audio.tts", detail: error.localizedDescription)
        }
    }

    private nonisolated func sidecarScript() -> String? {
        Bundle.main.url(forResource: "tts", withExtension: "py", subdirectory: "tts")?.path
            ?? Bundle.main.url(forResource: "tts", withExtension: "py")?.path
    }

    private nonisolated func resolvePython(configured: String) -> String? {
        let candidate = URL(fileURLWithPath: configured).appendingPathComponent("bin/python")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate.path : nil
    }

    private nonisolated func resolveModel(configured: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            configured,
            "\(home)/Library/Application Support/GadgetMaker/tts/models/mlx-community__Qwen3-TTS-12Hz-1.7B-Base-bf16",
            "\(home)/Library/Application Support/GadgetCut/tts/models/mlx-community__Qwen3-TTS-12Hz-1.7B-Base-bf16"
        ]
        for path in candidates where !path.isEmpty {
            if isUsableModel(at: path) {
                return path
            }
        }
        return nil
    }

    /// config.json alone is not enough to load Qwen3-TTS: the MLX loader also
    /// needs weights and the speech tokenizer directory.
    private nonisolated func isUsableModel(at path: String) -> Bool {
        let manager = FileManager.default
        let hasConfig = manager.fileExists(atPath: path + "/config.json")
        let hasWeights = manager.fileExists(atPath: path + "/model.safetensors")
            || manager.fileExists(atPath: path + "/model.safetensors.index.json")
        let hasSpeechTokenizer = manager.fileExists(atPath: path + "/speech_tokenizer")
        return hasConfig && hasWeights && hasSpeechTokenizer
    }

    private func cacheKey(text: String, configuration: Configuration) -> String {
        let model = resolveModel(configured: configuration.modelPath) ?? configuration.modelPath
        let stamp: String
        if let attributes = try? FileManager.default.attributesOfItem(atPath: configuration.refAudioPath),
           let size = attributes[.size] as? Int,
           let date = attributes[.modificationDate] as? Date {
            stamp = "\(size)-\(Int(date.timeIntervalSince1970))"
        } else {
            stamp = "missing"
        }
        let engine = resolvePython(configured: configuration.venvPath) == nil ? "say" : "qwen"
        let raw = [
            engine, text, model, configuration.refAudioPath, stamp,
            configuration.language, String(format: "%.2f", configuration.speed)
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return (engine == "say" ? "say-" : "") + digest.map { String(format: "%02x", $0) }.joined()
    }

    private func engine(for cacheKey: String) -> Engine {
        cacheKey.hasPrefix("say-") ? .system : .qwen
    }

    // MARK: Audio conversion

    static func duration(of url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Reads any AIFF/WAV the engines produce and writes 48 kHz mono float WAV.
    static func convertToStandardWav(source: URL, destination: URL) throws -> Double {
        let input = try AVAudioFile(forReading: source)
        let inputFormat = input.processingFormat
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 1,
            interleaved: false
        ) else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "cannot create 48k mono format")
        }
        let inputFrames = AVAudioFrameCount(input.length)
        guard inputFrames > 0, let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inputFrames) else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "empty audio")
        }
        try input.read(into: inputBuffer)
        let ratio = 48_000 / max(inputFormat.sampleRate, 1)
        let outputCapacity = AVAudioFrameCount(Double(inputFrames) * ratio) + 4_096
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "cannot create converter")
        }
        var supplied = false
        var conversionError: NSError?
        converter.convert(to: outputBuffer, error: &conversionError) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return inputBuffer
        }
        if let conversionError {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: conversionError.localizedDescription)
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        let output = try AVAudioFile(
            forWriting: destination,
            settings: outputFormat.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        try output.write(from: outputBuffer)
        return Double(outputBuffer.frameLength) / 48_000
    }
}

// MARK: - Voice bootstrap

/// One-time setup for the app-owned voice profile.
///
/// The approved reference clip lives with the earlier GadgetMaker install. On
/// first launch we copy it into GadgetCut's own profile, never moving or
/// deleting the original. Custom user paths are left untouched.
enum VoiceBootstrap {
    private static let legacyDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/GadgetMaker/tts/voice-ref", isDirectory: true)

    /// Returns the file names that were copied. Empty when nothing was needed.
    @discardableResult
    static func copyReferenceIfNeeded(refAudioPath: String, refTextPath: String) -> [String] {
        let manager = FileManager.default
        let audioDestination = URL(fileURLWithPath: refAudioPath)
        let textDestination = URL(fileURLWithPath: refTextPath)

        // Only seed the default app-owned profile; never overwrite or surprise
        // a user who picked a custom reference elsewhere.
        guard audioDestination.path.contains("/Application Support/GadgetCut/") else { return [] }

        let sourceAudio = legacyDirectory.appendingPathComponent("ref.wav")
        let sourceText = legacyDirectory.appendingPathComponent("ref.txt")
        guard manager.fileExists(atPath: sourceAudio.path) else { return [] }

        var copied: [String] = []
        do {
            try manager.createDirectory(at: audioDestination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !manager.fileExists(atPath: audioDestination.path) {
                try manager.copyItem(at: sourceAudio, to: audioDestination)
                copied.append("ref.wav")
            }
            if manager.fileExists(atPath: sourceText.path),
               !manager.fileExists(atPath: textDestination.path) {
                try manager.createDirectory(at: textDestination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: sourceText, to: textDestination)
                copied.append("ref.txt")
            }
        } catch {
            DebugLogger.shared.warn("Voice", "reference seed failed: \(error.localizedDescription)")
        }
        return copied
    }
}

// MARK: - Pronunciation dictionary
/// Applied to TTS input only. Visible captions always keep the source spelling.
enum PronunciationDictionary {
    private static let entries: [(String, String)] = [
        ("가젯컷", "가제트컷"),
        ("가젯", "가제트"),
        ("ASOMETECH", "아소메텍"),
        ("UGREEN", "유그린"),
        ("USB-C", "유에스비 씨"),
        ("USB", "유에스비"),
        ("TFT", "티에프티"),
        ("GaN", "질화갈륨"),
        ("140W", "백사십 와트"),
        ("100W", "백 와트"),
        ("65W", "육십오 와트"),
        ("PD 3.1", "피디 쓰리 포인트 원")
    ]

    static func apply(_ text: String) -> String {
        var result = text
        for (source, spoken) in entries {
            result = result.replacingOccurrences(of: source, with: spoken, options: [.caseInsensitive])
        }
        return result
    }
}
