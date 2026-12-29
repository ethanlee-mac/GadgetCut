import Foundation

// MARK: - TTSClient

/// Line-oriented client for the bundled `tts.py` daemon.
/// One request is in flight at a time; the daemon keeps the model warm between
/// sentences, which is the difference between a 20 s and a 1 s first sentence.
actor TTSClient {
    struct Response: Decodable {
        let ok: Bool
        let path: String?
        let duration: Double?
        let bytes: Int?
        let sampleRate: Int?
        let error: String?

        enum CodingKeys: String, CodingKey {
            case ok, path, duration, bytes, error
            case sampleRate = "sample_rate"
        }
    }

    private struct Request: Encodable {
        let cmd = "synth"
        let engine: String
        let model: String
        let text: String
        let out: String
        let language: String
        let refAudio: String?
        let refText: String?
        let temperature: Double?
        let topP: Double?
        let topK: Int?
        let repetitionPenalty: Double?
        let maxTokens: Int?

        enum CodingKeys: String, CodingKey {
            case cmd, engine, model, text, out, language, temperature
            case refAudio = "ref_audio"
            case refText = "ref_text"
            case topP = "top_p"
            case topK = "top_k"
            case repetitionPenalty = "repetition_penalty"
            case maxTokens = "max_tokens"
        }
    }

    /// Qwen3-TTS sampling options. Nil fields are omitted from the request.
    struct Options {
        var temperature: Double? = nil
        var topP: Double? = nil
        var topK: Int? = nil
        var repetitionPenalty: Double? = nil
        var maxTokens: Int? = nil
    }

    enum ClientError: LocalizedError {
        case launch(String)
        case terminated(String)
        case timeout
        case busy
        case badResponse(String)

        var errorDescription: String? {
            switch self {
            case .launch(let message): return "TTS launch failed: \(message)"
            case .terminated(let message): return "TTS daemon stopped: \(message)"
            case .timeout: return "TTS request timed out"
            case .busy: return "TTS request already running"
            case .badResponse(let message): return "TTS response invalid: \(message)"
            }
        }
    }

    private var process: Process?
    private var inputPipe: Pipe?
    private var outputPipe: Pipe?
    private var stderrPipe: Pipe?
    private var buffer = Data()
    private var waiter: CheckedContinuation<Response, Error>?
    private var busy = false
    private var stderrTail = ""
    private var generation = 0
    private let requestEncoder = JSONEncoder()
    private let responseDecoder = JSONDecoder()

    var isRunning: Bool { process?.isRunning == true }

    func start(python: String, script: String, environment: [String: String] = [:]) throws {
        if isRunning { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = [script, "daemon"]
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        for (key, value) in environment { env[key] = value }
        process.environment = env
        process.standardInput = Pipe()
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        guard let stdin = process.standardInput as? Pipe,
              let stdout = process.standardOutput as? Pipe,
              let stderr = process.standardError as? Pipe else {
            throw ClientError.launch("could not create pipes")
        }
        self.process = process
        self.inputPipe = stdin
        self.outputPipe = stdout
        self.stderrPipe = stderr
        generation += 1
        let myGeneration = generation

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { await self?.consume(data, generation: myGeneration) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            Task { await self?.appendStderr(text, generation: myGeneration) }
        }
        process.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            Task { await self?.terminated(code: status, generation: myGeneration) }
        }
        do {
            try process.run()
        } catch {
            cleanup()
            throw ClientError.launch(error.localizedDescription)
        }
    }

    func stop() {
        generation += 1
        // A pending synthesize continuation must not hang forever when the
        // client is stopped during a config change or cancelled export.
        failWaiter(ClientError.terminated("stopped"))
        if let stdin = inputPipe?.fileHandleForWriting {
            try? stdin.write(contentsOf: Data("{\"cmd\":\"bye\"}\n".utf8))
        }
        process?.terminationHandler = nil
        process?.terminate()
        cleanup()
    }

    func synthesize(
        text: String,
        engine: TTSEngine,
        model: String,
        out: URL,
        language: String,
        refAudio: String?,
        refText: String?,
        timeout: TimeInterval,
        options: Options = Options()
    ) async throws -> Response {
        guard !busy else { throw ClientError.busy }
        guard isRunning else {
            throw ClientError.terminated("not running")
        }
        guard let stdin = inputPipe?.fileHandleForWriting else {
            throw ClientError.terminated("not running")
        }
        busy = true
        defer { busy = false }
        let myGeneration = generation
        let request = Request(
            engine: engine.rawValue,
            model: model,
            text: text,
            out: out.path,
            language: language,
            refAudio: refAudio,
            refText: refText,
            temperature: options.temperature,
            topP: options.topP,
            topK: options.topK,
            repetitionPenalty: options.repetitionPenalty,
            maxTokens: options.maxTokens
        )
        let data = try requestEncoder.encode(request)
        guard var line = String(data: data, encoding: .utf8) else {
            throw ClientError.badResponse("encoding")
        }
        line += "\n"
        try stdin.write(contentsOf: Data(line.utf8))

        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(timeout, 1) * 1_000_000_000))
            await self?.timeoutIfPending(generation: myGeneration)
        }
        defer { timeoutTask.cancel() }

        let response = try await withCheckedThrowingContinuation { continuation in
            self.waiter = continuation
        }

        if myGeneration == generation, !response.ok {
            throw ClientError.badResponse(response.error ?? "unknown")
        }
        return response
    }

    // MARK: Pipe handling

    private func consume(_ data: Data, generation expected: Int) {
        guard expected == generation else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let decoded = try? responseDecoder.decode(Response.self, from: Data(line.utf8)) else {
                continue
            }
            if let waiter {
                self.waiter = nil
                waiter.resume(returning: decoded)
            }
        }
    }

    private func appendStderr(_ text: String, generation expected: Int) {
        guard expected == generation else { return }
        stderrTail += text
        if stderrTail.count > 4_000 {
            stderrTail = String(stderrTail.suffix(4_000))
        }
    }

    private func timeoutIfPending(generation expected: Int) {
        guard expected == generation, let waiter else { return }
        self.waiter = nil
        waiter.resume(throwing: ClientError.timeout)
    }

    private func terminated(code: Int32, generation expected: Int) {
        guard expected == generation else { return }
        let message = "exit \(code) · \(stderrTail.suffix(400))"
        failWaiter(ClientError.terminated(message))
        cleanup()
    }

    private func failWaiter(_ error: Error) {
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(throwing: error)
    }

    private func cleanup() {
        process?.terminationHandler = nil
        inputPipe?.fileHandleForReading.readabilityHandler = nil
        inputPipe?.fileHandleForWriting.readabilityHandler = nil
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        process = nil
        inputPipe = nil
        outputPipe = nil
        stderrPipe = nil
        buffer.removeAll()
        stderrTail = ""
        busy = false
    }
}
