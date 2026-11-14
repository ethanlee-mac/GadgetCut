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
        var pronunciationEntries: [PronunciationEntry] = PronunciationDictionary.defaults
    }

    struct Result {
        let url: URL
        let duration: Double
        let engine: Engine
        let usedFallback: Bool
    }

    /// What the UI should show before synthesis runs. The model path is the one
    /// actually resolved by scanning the configured folder, not merely the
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
        let spoken = configuration.applyDictionary
            ? PronunciationDictionary.apply(trimmed, entries: configuration.pronunciationEntries)
            : trimmed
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
        let started = Date()
        var final: Result?
        for attempt in 0..<2 {
            let temporary = cacheDirectory.appendingPathComponent("tmp-\(UUID().uuidString).wav")
            let output = cacheDirectory.appendingPathComponent("tmp-final-\(UUID().uuidString).wav")
            defer {
                try? FileManager.default.removeItem(at: temporary)
                try? FileManager.default.removeItem(at: output)
            }
            let response = try await client.synthesize(
                text: text,
                model: model,
                out: temporary,
                language: configuration.language,
                refAudio: configuration.refAudioPath,
                refText: Self.referenceText(at: configuration.refTextPath),
                timeout: firstRequest ? 300 : 120,
                temperature: attempt == 0 ? 0.70 : 0.45
            )
            firstRequest = false
            guard response.ok, FileManager.default.fileExists(atPath: temporary.path) else {
                throw TTSClient.ClientError.badResponse(response.error ?? "missing output")
            }
            let duration = try Self.convertToStandardWav(source: temporary, destination: output)
            let plausible = Self.isPlausible(duration: duration, for: text)
            if plausible || attempt == 1 {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: output, to: destination)
                final = Result(url: destination, duration: duration, engine: .qwen, usedFallback: false)
                if !plausible {
                    DebugLogger.shared.warn(
                        "TTS",
                        String(format: "Qwen output still looks degenerate · %.2fs for %d chars", duration, text.count)
                    )
                }
                break
            }
            DebugLogger.shared.warn(
                "TTS",
                String(format: "Qwen output looks degenerate · %.2fs for %d chars · retrying at lower temperature", duration, text.count)
            )
        }
        guard let final else {
            throw TTSClient.ClientError.badResponse("no qwen result")
        }
        let wall = Date().timeIntervalSince(started)
        let rtf = wall / max(final.duration, 0.001)
        DebugLogger.shared.perf("TTS", String(format: "qwen %.2fs audio in %.2fs · RTF %.3f", final.duration, wall, rtf))
        if rtf > 1.0 {
            DebugLogger.shared.warn("TTS", String(format: "RTF %.2f above the 1.0 ceiling", rtf))
        }
        return final
    }

    /// The model wants the transcript itself, not the transcript's file path.
    /// Passing the path made the reference-conditioned generation collapse into
    /// babbling, so read the file here and keep the daemon protocol text-only.
    static func referenceText(at path: String) -> String? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Qwen can occasionally fall into a short repetition loop ("리리리…")
    /// or run far past the text length. A second sample at a lower
    /// temperature is cheaper than shipping that audio to Export.
    private static func isPlausible(duration: Double, for text: String) -> Bool {
        let characters = max(text.count, 1)
        let lower = Double(characters) * 0.10
        let upper = max(5.0, Double(characters) * 0.35)
        return duration >= lower && duration <= upper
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
        let modelsRoot = "\(home)/Library/Application Support/GadgetCut/tts/models"
        var candidates: [String] = [configured, modelsRoot]
        if let names = try? FileManager.default.contentsOfDirectory(atPath: modelsRoot) {
            for name in names.sorted() {
                candidates.append("\(modelsRoot)/\(name)")
            }
        }
        var seen = Set<String>()
        for path in candidates where !path.isEmpty {
            guard seen.insert(path).inserted else { continue }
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
        let stamp = Self.fileStamp(at: configuration.refAudioPath)
        let textStamp = Self.fileStamp(at: configuration.refTextPath)
        let engine = resolvePython(configured: configuration.venvPath) == nil ? "say" : "qwen"
        let dictionary = configuration.applyDictionary
            ? configuration.pronunciationEntries
                .map { "\($0.source)=\($0.spoken)" }
                .joined(separator: ";")
            : "off"
        let raw = [
            "tts-v3", engine, text, model,
            configuration.refAudioPath, stamp,
            configuration.refTextPath, textStamp,
            configuration.language, String(format: "%.2f", configuration.speed), dictionary
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return (engine == "say" ? "say-" : "") + digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func fileStamp(at path: String) -> String {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? Int,
              let date = attributes[.modificationDate] as? Date else {
            return "missing"
        }
        return "\(size)-\(Int(date.timeIntervalSince1970))"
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
