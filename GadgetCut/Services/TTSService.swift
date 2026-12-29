import AVFoundation
import CryptoKit
import Foundation

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    var value: Data {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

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

        init(_ engine: TTSEngine) {
            switch engine {
            case .qwen: self = .qwen
            }
        }

        var displayName: String {
            switch self {
            case .qwen: return TTSEngine.qwen.displayName
            case .system: return "macOS say"
            }
        }
    }

    struct QwenOptions {
        /// "app" follows the UI language; otherwise "auto"/"korean"/"english".
        var language: String = "app"
        var temperature: Double = 0.70
        var topP: Double = 0.90
        var topK: Int = 0
        var repetitionPenalty: Double = 1.5
        var maxTokens: Int = 0

        var cacheToken: String {
            [language, String(format: "%.2f", temperature), String(format: "%.2f", topP),
             "\(topK)", String(format: "%.2f", repetitionPenalty), "\(maxTokens)"]
                .joined(separator: ",")
        }
    }

    struct Configuration {
        var engine: TTSEngine = .qwen
        var modelPath: String
        var venvPath: String
        var refAudioPath: String
        var refTextPath: String
        var language: String
        var speed: Double
        var applyDictionary: Bool
        var allowFallback: Bool
        var pronunciationEntries: [PronunciationEntry] = PronunciationDictionary.defaults
        var normalizationRules: SpeechTextNormalizer.Rules = .default
        var qwen: QwenOptions = QwenOptions()

        /// Qwen wants a language code; the UI may say "follow the app".
        var resolvedQwenLanguage: String {
            let configured = qwen.language.trimmingCharacters(in: .whitespacesAndNewlines)
            if configured.isEmpty || configured == "app" {
                return language
            }
            return configured
        }
    }

    /// Single place that maps persisted settings to a synthesis request, so
    /// Settings, Compose previews and Export cannot drift apart.
    ///
    /// `voiceLanguageOverride` is used by dubbing: a project whose scenes were
    /// translated has to be spoken in the target language, not the UI language.
    /// `voiceProfileID` selects a library entry; `nil` means the app-wide
    /// active voice.
    static func configuration(
        settings: AppSettings,
        language: AppLanguage,
        voiceLanguageOverride: String? = nil,
        voiceProfileID: UUID? = nil
    ) -> Configuration {
        let profile = settings.voiceProfile(id: voiceProfileID)
        return Configuration(
            engine: settings.ttsEngine,
            modelPath: settings.ttsModelPath,
            venvPath: settings.ttsVenvPath,
            refAudioPath: profile?.refAudioPath ?? settings.voiceRefPath,
            refTextPath: profile?.refTextPath ?? settings.voiceRefTextPath,
            language: voiceLanguageOverride ?? (language.resolvedCode == "ko" ? "Korean" : "English"),
            speed: settings.ttsSpeed,
            applyDictionary: settings.ttsNormalizationEnabled,
            allowFallback: settings.ttsFallbackEnabled,
            pronunciationEntries: settings.pronunciationEntries,
            normalizationRules: settings.speechNormalizationRules,
            qwen: QwenOptions(
                language: settings.qwenLanguage,
                temperature: settings.qwenTemperature,
                topP: settings.qwenTopP,
                topK: settings.qwenTopK,
                repetitionPenalty: settings.qwenRepetitionPenalty,
                maxTokens: settings.qwenMaxTokens
            )
        )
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
        var engine: TTSEngine
        var configuredModelPath: String
        var resolvedModelPath: String?
        var pythonPath: String?
        var scriptPath: String?
        var refAudioPath: String
        var refTextPath: String
        var refAudioExists: Bool
        var refTextExists: Bool

        var refTextRequired: Bool { engine.requiresReferenceTranscript }

        var isReady: Bool {
            resolvedModelPath != nil && pythonPath != nil && scriptPath != nil
                && refAudioExists && (refTextExists || !refTextRequired)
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
            if refTextRequired && !refTextExists { keys.append("refText") }
            return keys
        }
    }

    private var client: TTSClient?
    private var clientKey = ""
    private var firstRequest = true
    private var loggedFallback = false
    private var systemVoice: String?
    private var systemVoiceChecked = false
    /// Serializes synthesis across preview and export. The sidecar supports one
    /// request at a time; without this gate a preview and an export sentence
    /// can race and the client returns `.busy`.
    private let gate = TTSSynthesisGate()

    private let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GadgetCut/tts/cache", isDirectory: true)
    }()

    // MARK: Public

    /// The exact text that reaches the engine. Shared with the cache lookup so
    /// a preview can measure what Export will synthesize.
    private static func spokenText(text: String, configuration: Configuration) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "empty sentence")
        }
        // A lone `×` reaches Qwen as the Unicode name ("곱하기 싸인"), so sizes
        // are spelled out here for every engine and every stored script.
        let normalized = SpeechTextNormalizer.normalize(
            trimmed,
            language: configuration.language,
            rules: configuration.normalizationRules
        )
        // The pronunciation dictionary holds Korean terms. Applying it to an
        // English dubbing pass would rewrite words that are already correct.
        return (configuration.applyDictionary && normalized.containsHangul)
            ? PronunciationDictionary.apply(normalized, entries: configuration.pronunciationEntries)
            : normalized
    }

    /// Audio already on disk for this sentence, without synthesizing anything.
    /// Preview timing reads this so a spoken scene cuts where Export cuts.
    nonisolated func cachedAudio(text: String, configuration: Configuration) -> Result? {
        guard let spoken = try? Self.spokenText(text: text, configuration: configuration) else {
            return nil
        }
        let key = cacheKey(text: spoken, configuration: configuration)
        let url = cacheDirectory.appendingPathComponent("\(key).wav")
        if let cached = Self.cachedResult(cacheURL: url, cacheKey: key) { return cached }
        // Export may have used the system voice for this sentence.
        let fallbackKey = cacheKey(text: spoken, configuration: configuration, forceFallback: true)
        let fallbackURL = cacheDirectory.appendingPathComponent("\(fallbackKey).wav")
        return Self.cachedResult(cacheURL: fallbackURL, cacheKey: fallbackKey)
    }

    func synthesize(text: String, configuration: Configuration) async throws -> Result {
        let spoken = try Self.spokenText(text: text, configuration: configuration)
        try prepareCacheDirectory()

        let cacheKey = self.cacheKey(text: spoken, configuration: configuration)
        let cacheURL = cacheDirectory.appendingPathComponent("\(cacheKey).wav")
        if let cached = cachedResult(cacheURL: cacheURL, cacheKey: cacheKey) {
            return cached
        }

        // The `say` fallback gets its own key. Sharing the engine key meant the
        // system voice was cached as engine output and then replayed even after
        // the model and reference were fixed.
        let fallbackKey = self.cacheKey(
            text: spoken,
            configuration: configuration,
            forceFallback: true
        )
        let fallbackURL = cacheDirectory.appendingPathComponent("\(fallbackKey).wav")

        // Cache misses share one synthesis slot. Re-check the cache after
        // waiting: another caller may have produced the same sentence already.
        await gate.acquire()
        do {
            try Task.checkCancellation()
            if let cached = cachedResult(cacheURL: cacheURL, cacheKey: cacheKey) {
                await gate.release()
                return cached
            }
            let result = try await synthesizeUnlocked(
                text: spoken,
                configuration: configuration,
                cacheURL: cacheURL,
                fallbackKey: fallbackKey,
                fallbackURL: fallbackURL
            )
            await gate.release()
            return result
        } catch {
            await gate.release()
            throw error
        }
    }

    private func cachedResult(cacheURL: URL, cacheKey: String) -> Result? {
        Self.cachedResult(cacheURL: cacheURL, cacheKey: cacheKey)
    }

    private nonisolated static func cachedResult(cacheURL: URL, cacheKey: String) -> Result? {
        guard FileManager.default.fileExists(atPath: cacheURL.path),
              let duration = duration(of: cacheURL), duration > 0.05 else {
            return nil
        }
        DebugLogger.shared.cache("TTS", "hit \(cacheURL.lastPathComponent) · \(String(format: "%.2f", duration))s")
        return Result(url: cacheURL, duration: duration, engine: engine(for: cacheKey), usedFallback: cacheKey.hasPrefix("say-"))
    }

    private func synthesizeUnlocked(
        text: String,
        configuration: Configuration,
        cacheURL: URL,
        fallbackKey: String,
        fallbackURL: URL
    ) async throws -> Result {
        let engine = configuration.engine
        let refTextReady = !engine.requiresReferenceTranscript
            || Self.referenceText(at: configuration.refTextPath) != nil
        if let model = resolveModel(for: engine, configured: configuration.modelPath),
           let python = resolvePython(configured: configuration.venvPath),
           let script = sidecarScript(),
           FileManager.default.fileExists(atPath: configuration.refAudioPath),
           refTextReady {
            do {
                let result = try await synthesizeWithSidecar(
                    text: text,
                    engine: engine,
                    model: model,
                    python: python,
                    script: script,
                    configuration: configuration,
                    destination: cacheURL
                )
                return result
            } catch {
                DebugLogger.shared.warn("TTS", "\(engine.displayName) failed: \(error.localizedDescription)")
                await stopClient()
            }
        } else {
            DebugLogger.shared.warn(
                "TTS",
                "\(engine.displayName) unavailable · model/venv/reference incomplete"
            )
        }

        guard configuration.allowFallback else {
            throw AppError(.model, 1, messageKey: "error.model.tts", detail: "voice setup incomplete and fallback disabled")
        }
        if let cached = cachedResult(cacheURL: fallbackURL, cacheKey: fallbackKey) {
            return cached
        }
        let fallback = try synthesizeWithSystemVoice(
            text: text,
            speed: configuration.speed,
            destination: fallbackURL,
            allowDictionary: false
        )
        if !loggedFallback {
            loggedFallback = true
            DebugLogger.shared.warn("TTS", "using macOS say fallback · \(fallback.durationText)")
        }
        return Result(url: fallbackURL, duration: fallback.duration, engine: .system, usedFallback: true)
    }

    func shutdown() async {
        await stopClient()
    }

    nonisolated func setupReport(configuration: Configuration) -> SetupReport {
        let engine = configuration.engine
        return SetupReport(
            engine: engine,
            configuredModelPath: configuration.modelPath,
            resolvedModelPath: resolveModel(for: engine, configured: configuration.modelPath),
            pythonPath: resolvePython(configured: configuration.venvPath),
            scriptPath: sidecarScript(),
            refAudioPath: configuration.refAudioPath,
            refTextPath: configuration.refTextPath,
            refAudioExists: FileManager.default.fileExists(atPath: configuration.refAudioPath),
            refTextExists: Self.referenceText(at: configuration.refTextPath) != nil
        )
    }

    // MARK: Sidecar

    private func synthesizeWithSidecar(
        text: String,
        engine: TTSEngine,
        model: String,
        python: String,
        script: String,
        configuration: Configuration,
        destination: URL
    ) async throws -> Result {
        let key = "\(python)|\(script)|\(engine.rawValue)|\(model)|\(configuration.refAudioPath)"
        let started = Date()
        let options = Self.clientOptions(configuration: configuration)
        var final: Result?
        var retried = false
        var restarted = false
        var isColdStart = false
        var attempt = 0
        while attempt < 2 {
            do {
                let client = try await ensureClient(key: key, python: python, script: script)
                isColdStart = firstRequest
                let outcome = try await synthesizeWithClient(
                    client: client,
                    text: text,
                    engine: engine,
                    model: model,
                    configuration: configuration,
                    destination: destination,
                    options: options
                )
                final = outcome.result
                retried = outcome.retried
                break
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                // A crashed, wedged, or unlaunchable daemon gets one fresh
                // start before giving up to the caller (which may fall back).
                if attempt == 0, !restarted, Self.isRecoverableSidecarFailure(error) {
                    restarted = true
                    DebugLogger.shared.warn(
                        "TTS",
                        "\(engine.displayName) sidecar failed · restarting once · \(error.localizedDescription)"
                    )
                    await stopClient()
                    attempt += 1
                    continue
                }
                throw error
            }
        }
        guard let final else {
            throw TTSClient.ClientError.badResponse("no \(engine.rawValue) result")
        }
        let wall = Date().timeIntervalSince(started)
        let rtf = wall / max(final.duration, 0.001)
        let stage = isColdStart ? "cold" : "steady"
        var notes = ""
        if retried { notes += " · retry" }
        if restarted { notes += " · restarted" }
        DebugLogger.shared.perf(
            "TTS",
            String(
                format: "%@ %@ %.2fs audio in %.2fs · RTF %.3f%@",
                engine.logName, stage, final.duration, wall, rtf, notes
            )
        )
        // Only steady-state synthesis is a fair target check; the cold request
        // is excluded on purpose (it measures first-load, not throughput).
        if !isColdStart && rtf > 1.0 {
            DebugLogger.shared.warn("TTS", String(format: "steady RTF %.2f above the 1.0 ceiling", rtf))
        }
        return final
    }

    /// Reuses the warm sidecar, or starts a fresh one when the daemon died
    /// between sentences (config change and recovery both land here).
    private func ensureClient(key: String, python: String, script: String) async throws -> TTSClient {
        if let existing = client, clientKey == key {
            let alive = await existing.isRunning
            if alive { return existing }
        }
        await stopClient()
        let newClient = TTSClient()
        try await newClient.start(python: python, script: script)
        client = newClient
        clientKey = key
        firstRequest = true
        return newClient
    }

    /// Only transport/process failures are worth a fresh daemon. A protocol
    /// error from a live model would just repeat the same bad answer.
    nonisolated static func isRecoverableSidecarFailure(_ error: Error) -> Bool {
        guard let clientError = error as? TTSClient.ClientError else { return false }
        switch clientError {
        case .terminated, .launch, .timeout:
            return true
        case .busy, .badResponse:
            return false
        }
    }

    private func synthesizeWithClient(
        client: TTSClient,
        text: String,
        engine: TTSEngine,
        model: String,
        configuration: Configuration,
        destination: URL,
        options: TTSClient.Options
    ) async throws -> (result: Result, retried: Bool) {
        var final: Result?
        var retried = false
        for attempt in 0..<2 {
            if attempt > 0 { retried = true }
            let temporary = cacheDirectory.appendingPathComponent("tmp-\(UUID().uuidString).wav")
            let output = cacheDirectory.appendingPathComponent("tmp-final-\(UUID().uuidString).wav")
            defer {
                try? FileManager.default.removeItem(at: temporary)
                try? FileManager.default.removeItem(at: output)
            }
            var attemptOptions = options
            if engine == .qwen && attempt == 1 {
                attemptOptions.temperature = 0.45
            }
            let response = try await client.synthesize(
                text: text,
                engine: engine,
                model: model,
                out: temporary,
                language: configuration.resolvedQwenLanguage,
                refAudio: configuration.refAudioPath,
                refText: engine.requiresReferenceTranscript
                    ? Self.referenceText(at: configuration.refTextPath)
                    : nil,
                timeout: firstRequest ? 300 : 120,
                options: attemptOptions
            )
            firstRequest = false
            guard response.ok, FileManager.default.fileExists(atPath: temporary.path) else {
                throw TTSClient.ClientError.badResponse(response.error ?? "missing output")
            }
            var duration = try Self.convertToStandardWav(source: temporary, destination: output)
            if abs(configuration.speed - 1.0) > 0.001 {
                duration = try Self.applySpeed(to: output, factor: configuration.speed)
            }
            let plausible = Self.isPlausible(duration: duration, for: text)
            if plausible || attempt == 1 {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: output, to: destination)
                final = Result(url: destination, duration: duration, engine: Engine(engine), usedFallback: false)
                if !plausible {
                    DebugLogger.shared.warn(
                        "TTS",
                        String(
                            format: "%@ output still looks degenerate · %.2fs for %d chars",
                            engine.displayName, duration, text.count
                        )
                    )
                }
                break
            }
            DebugLogger.shared.warn(
                "TTS",
                String(
                    format: "%@ output looks degenerate · %.2fs for %d chars · retrying",
                    engine.displayName, duration, text.count
                )
            )
        }
        guard let final else {
            throw TTSClient.ClientError.badResponse("no \(engine.rawValue) result")
        }
        return (final, retried)
    }

    /// Maps the Qwen3-TTS sampling options onto a sidecar request.
    nonisolated static func clientOptions(configuration: Configuration) -> TTSClient.Options {
        let qwen = configuration.qwen
        return TTSClient.Options(
            temperature: qwen.temperature,
            topP: qwen.topP,
            topK: qwen.topK > 0 ? qwen.topK : nil,
            repetitionPenalty: qwen.repetitionPenalty,
            maxTokens: qwen.maxTokens > 0 ? qwen.maxTokens : nil
        )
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

    private struct ProcessOutput {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    /// Runs a short-lived helper with a hard timeout and concurrent pipe
    /// draining. Waiting on a pipe after `waitUntilExit` could deadlock once
    /// the child filled the pipe buffer, and an unbounded wait could pin the
    /// TTS actor forever.
    private static func runProcess(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> ProcessOutput {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        let terminated = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in terminated.signal() }
        try process.run()

        let outBox = LockedData()
        let errBox = LockedData()
        let readers = DispatchGroup()
        readers.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.value = stdout.fileHandleForReading.readDataToEndOfFile()
            readers.leave()
        }
        readers.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.value = stderr.fileHandleForReading.readDataToEndOfFile()
            readers.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while terminated.wait(timeout: .now() + 0.05) == .timedOut {
            if Task.isCancelled {
                if process.isRunning { process.terminate() }
                throw CancellationError()
            }
            if Date() >= deadline {
                if process.isRunning { process.terminate() }
                throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "say timed out")
            }
        }
        readers.wait()
        return ProcessOutput(status: process.terminationStatus, stdout: outBox.value, stderr: errBox.value)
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
        var arguments: [String] = []
        if let voice = koreanVoice() {
            arguments += ["-v", voice]
        }
        let rate = Int((178 * max(speed, 0.5)).rounded())
        arguments += ["-r", "\(rate)", "-o", temporary.path, text]
        let output = try Self.runProcess(
            executablePath: "/usr/bin/say",
            arguments: arguments,
            timeout: 60
        )
        try Task.checkCancellation()
        guard output.status == 0,
              FileManager.default.fileExists(atPath: temporary.path) else {
            let message = String(decoding: output.stderr, as: UTF8.self)
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "say failed: \(message.suffix(300))")
        }
        let duration = try Self.convertToStandardWav(source: temporary, destination: destination)
        return FallbackResult(duration: duration)
    }

    private func koreanVoice() -> String? {
        if systemVoiceChecked { return systemVoice }
        systemVoiceChecked = true
        do {
            let output = try Self.runProcess(
                executablePath: "/usr/bin/say",
                arguments: ["-v", "?"],
                timeout: 5
            )
            let text = String(decoding: output.stdout, as: UTF8.self)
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

    private var cacheTrimmed = false

    private func prepareCacheDirectory() throws {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        } catch {
            throw AppError(.cache, 1, messageKey: "error.audio.tts", detail: error.localizedDescription)
        }
        if !cacheTrimmed {
            cacheTrimmed = true
            Self.trimCache(at: cacheDirectory)
        }
    }

    // MARK: Cache maintenance

    /// Keeps the cache from growing forever. Old takes go first, then the
    /// oldest overflow above `maximumBytes`; nothing younger than
    /// `minimumRetention` is evicted by the size cap, so an export that is
    /// running right now never loses the audio it just synthesized.
    nonisolated static func trimCache(
        at directory: URL,
        now: Date = Date(),
        maximumBytes: Int64 = 2_000_000_000,
        maximumAge: TimeInterval = 30 * 24 * 3600,
        minimumRetention: TimeInterval = 24 * 3600
    ) {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let entries = try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        var files: [(url: URL, size: Int64, modified: Date)] = []
        for url in entries {
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            let name = url.lastPathComponent
            guard url.pathExtension.lowercased() == "wav" || name.hasPrefix("tmp-") else { continue }
            let size = Int64(values?.fileSize ?? 0)
            let modified = values?.contentModificationDate ?? .distantPast
            files.append((url, size, modified))
        }

        var kept: [(url: URL, size: Int64, modified: Date)] = []
        for file in files {
            if now.timeIntervalSince(file.modified) > maximumAge {
                try? manager.removeItem(at: file.url)
            } else {
                kept.append(file)
            }
        }

        var total = kept.reduce(Int64(0)) { $0 + $1.size }
        guard total > maximumBytes else { return }
        for file in kept.sorted(by: { $0.modified < $1.modified }) {
            guard total > maximumBytes else { break }
            guard now.timeIntervalSince(file.modified) > minimumRetention else { continue }
            try? manager.removeItem(at: file.url)
            total -= file.size
        }
        DebugLogger.shared.info("TTS", "cache trimmed · \(total / 1_048_576)MB kept")
    }

    private nonisolated func sidecarScript() -> String? {
        Bundle.main.url(forResource: "tts", withExtension: "py", subdirectory: "tts")?.path
            ?? Bundle.main.url(forResource: "tts", withExtension: "py")?.path
    }

    private nonisolated func resolvePython(configured: String) -> String? {
        let candidate = URL(fileURLWithPath: configured).appendingPathComponent("bin/python")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate.path : nil
    }

    private nonisolated func resolveModel(for engine: TTSEngine, configured: String) -> String? {
        var candidates: [String] = []
        if !configured.isEmpty {
            candidates.append(configured)
        }
        for root in Self.modelSearchRoots() {
            candidates.append(root)
            if let names = try? FileManager.default.contentsOfDirectory(atPath: root) {
                for name in names.sorted() where !name.hasPrefix(".") {
                    candidates.append("\(root)/\(name)")
                }
            }
        }
        var seen = Set<String>()
        for path in candidates where !path.isEmpty {
            guard seen.insert(path).inserted else { continue }
            if Self.isUsableModel(at: path, engine: engine) {
                return path
            }
        }
        return nil
    }

    /// Folders that are scanned when the configured path is empty or wrong.
    /// Both the app-owned models folder and the external models library the
    /// user already keeps are checked; nothing is copied.
    nonisolated static func modelSearchRoots() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/Library/Application Support/GadgetCut/tts/models",
            "\(home)/Documents/Files/TTS-MLX-Audio-Models",
            "\(home)/Documents/Files",
        ]
    }

    /// Qwen3-TTS needs config.json, weights and the speech tokenizer folder.
    nonisolated static func isUsableModel(at path: String, engine: TTSEngine) -> Bool {
        let manager = FileManager.default
        guard manager.fileExists(atPath: path + "/config.json") else { return false }
        let hasWeights = manager.fileExists(atPath: path + "/model.safetensors")
            || manager.fileExists(atPath: path + "/model.safetensors.index.json")
        guard hasWeights else { return false }
        switch engine {
        case .qwen:
            return manager.fileExists(atPath: path + "/speech_tokenizer")
        }
    }

    nonisolated func cacheKey(text: String, configuration: Configuration, forceFallback: Bool = false) -> String {
        let engine = configuration.engine
        let model = resolveModel(for: engine, configured: configuration.modelPath)
            ?? configuration.modelPath
        let stamp = Self.fileStamp(at: configuration.refAudioPath)
        let textStamp = Self.fileStamp(at: configuration.refTextPath)
        let fallback = forceFallback || resolvePython(configured: configuration.venvPath) == nil
        let dictionary = configuration.applyDictionary
            ? configuration.pronunciationEntries
                .map { "\($0.source)=\($0.spoken)" }
                .joined(separator: ";")
            : "off"
        let options = configuration.qwen.cacheToken
        let raw = [
            "tts-v4", fallback ? "say" : engine.rawValue, text, model,
            configuration.refAudioPath, stamp,
            configuration.refTextPath, textStamp,
            configuration.language, String(format: "%.2f", configuration.speed), dictionary,
            configuration.normalizationRules.cacheToken, options
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        let prefix = fallback ? "say-" : "qwen-"
        return prefix + digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func fileStamp(at path: String) -> String {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? Int,
              let date = attributes[.modificationDate] as? Date else {
            return "missing"
        }
        return "\(size)-\(Int(date.timeIntervalSince1970))"
    }

    private nonisolated static func engine(for cacheKey: String) -> Engine {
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

    /// Time-stretches a file in place with the pitch preserved.
    ///
    /// Qwen3-TTS documents `speed` as unsupported, so this post-process keeps
    /// the Settings speed slider honest.
    @discardableResult
    static func applySpeed(to url: URL, factor: Double) throws -> Double {
        guard factor > 0.01, abs(factor - 1.0) > 0.001 else {
            return duration(of: url) ?? 0
        }
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent("tmp-speed-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: temporary) }

        let format: AVAudioFormat
        let sourceBuffer: AVAudioPCMBuffer
        let inputFrames: AVAudioFramePosition
        do {
            let input = try AVAudioFile(forReading: url)
            format = input.processingFormat
            inputFrames = input.length
            guard inputFrames > 0,
                  let buffer = AVAudioPCMBuffer(
                    pcmFormat: format,
                    frameCapacity: AVAudioFrameCount(inputFrames)
                  ) else {
                throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "empty audio")
            }
            sourceBuffer = buffer
            try input.read(into: buffer)
        }
        // A persisted settings file can hold any speed. Clamp once and use the
        // same value for the render loop, otherwise the expected length and the
        // actual pitch rate disagree and the loop grinds to its guard limit.
        let effectiveFactor = max(0.25, min(factor, 4.0))
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let timePitch = AVAudioUnitTimePitch()
        timePitch.rate = Float(effectiveFactor)
        engine.attach(player)
        engine.attach(timePitch)
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)

        let chunk: AVAudioFrameCount = 4_096
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunk)
        guard let renderBuffer = AVAudioPCMBuffer(
            pcmFormat: engine.manualRenderingFormat,
            frameCapacity: chunk
        ) else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "cannot allocate render buffer")
        }

        let sampleRate = format.sampleRate
        let expectedFrames = AVAudioFramePosition((Double(inputFrames) / effectiveFactor).rounded())
        var renderedFrames: AVAudioFramePosition = 0
        do {
            let output = try AVAudioFile(
                forWriting: temporary,
                settings: format.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            player.scheduleBuffer(sourceBuffer, at: nil, options: [])
            try engine.start()
            player.play()
            var finished = false
            var guardCount = 0
            while !finished && renderedFrames < expectedFrames && guardCount < 20_000 {
                guardCount += 1
                let status = try engine.renderOffline(chunk, to: renderBuffer)
                switch status {
                case .success:
                    let remaining = expectedFrames - renderedFrames
                    if renderBuffer.frameLength == 0 || remaining <= 0 {
                        finished = true
                    } else {
                        // The effect keeps returning full buffers with silence
                        // after the player ends, so trim to the exact length the
                        // rate implies.
                        renderBuffer.frameLength = min(
                            renderBuffer.frameLength,
                            AVAudioFrameCount(remaining)
                        )
                        try output.write(from: renderBuffer)
                        renderedFrames += AVAudioFramePosition(renderBuffer.frameLength)
                    }
                case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                    continue
                case .error:
                    throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "time pitch render failed")
                @unknown default:
                    finished = true
                }
            }
            engine.stop()
        }

        guard renderedFrames > 0 else {
            throw AppError(.audio, 1, messageKey: "error.audio.tts", detail: "time pitch produced no audio")
        }
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: temporary, to: url)
        return Double(renderedFrames) / sampleRate
    }
}

// MARK: - Synthesis gate

/// A FIFO async mutex. `TTSService` owns one gate so preview and export never
/// talk to the voice daemon at the same time.
actor TTSSynthesisGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}
