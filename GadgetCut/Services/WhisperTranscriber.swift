import Foundation

// MARK: - WhisperTranscriber

/// Transcribes a voice sample with the whisper.cpp CLI the user already has
/// on this Mac. Audio never leaves the Mac and no model is downloaded: the
/// app only discovers an existing `whisper-cli` and a ggml model file.
enum WhisperTranscriber {
    enum Outcome: Equatable {
        case text(String)
        case failure(Failure)
    }

    enum Failure: Equatable {
        case binaryMissing
        case modelMissing
        case launchFailed(String)
        case timedOut
        case failed(String)
        case empty

        var messageKey: String {
            switch self {
            case .binaryMissing: return "settings.voice.transcribe.binaryMissing"
            case .modelMissing: return "settings.voice.transcribe.modelMissing"
            case .launchFailed, .failed: return "settings.voice.transcribe.failed"
            case .timedOut: return "settings.voice.transcribe.timedOut"
            case .empty: return "settings.voice.transcribe.empty"
            }
        }
    }

    /// Whether auto-transcription can run at all, without paying for a process
    /// launch. Import uses this to skip the batch and explain why instead of
    /// showing one failure per sample.
    enum Availability: Equatable {
        case ready
        case binaryMissing
        case modelMissing

        var messageKey: String? {
            switch self {
            case .ready: return nil
            case .binaryMissing: return "settings.voice.transcribe.binaryMissing"
            case .modelMissing: return "settings.voice.transcribe.modelMissing"
            }
        }
    }

    /// A 3–20 s clip needs only a few seconds, but the first run loads the
    /// model from disk, so allow generous headroom.
    static let timeout: TimeInterval = 90

    private static let binaryNames = ["whisper-cli", "whisper-cpp", "whisper"]

    // MARK: Discovery

    /// First executable `whisper-cli` found in common locations or `PATH`.
    static func binaryURL() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var candidates = [
            URL(fileURLWithPath: "/opt/homebrew/bin/whisper-cli"),
            URL(fileURLWithPath: "/usr/local/bin/whisper-cli"),
            home.appendingPathComponent("bin/whisper-cli")
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for folder in path.split(separator: ":") {
                for name in binaryNames {
                    candidates.append(URL(fileURLWithPath: String(folder)).appendingPathComponent(name))
                }
            }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Prefers the large-v3-turbo model, then any other ggml model the user
    /// has, largest file first (bigger models transcribe better).
    static func modelURL() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = [
            home.appendingPathComponent("Library/Application Support/GadgetCut/whisper"),
            home.appendingPathComponent("Documents/Files/whisper"),
            home.appendingPathComponent("Library/Application Support/GadgetCut/models")
        ]
        let preferredNames = [
            "ggml-large-v3-turbo-q5_0.bin",
            "ggml-large-v3-turbo.bin",
            "ggml-large-v3.bin",
            "ggml-base.bin"
        ]
        for folder in folders {
            for name in preferredNames {
                let url = folder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        var extra: [(URL, Int)] = []
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            for url in files where url.lastPathComponent.hasPrefix("ggml-") && url.pathExtension == "bin" {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                extra.append((url, size))
            }
        }
        return extra.max { $0.1 < $1.1 }?.0
    }

    // MARK: Transcribe

    static func availability() -> Availability {
        guard binaryURL() != nil else { return .binaryMissing }
        guard modelURL() != nil else { return .modelMissing }
        return .ready
    }

    static func transcribe(fileURL: URL) async -> Outcome {
        guard let binary = binaryURL() else { return .failure(.binaryMissing) }
        guard let model = modelURL() else { return .failure(.modelMissing) }

        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-whisper-\(UUID().uuidString)")
        let textURL = base.appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at: textURL) }

        let process = Process()
        process.executableURL = binary
        process.arguments = [
            "-m", model.path,
            "-l", "auto",
            "-nt",
            "-np",
            "-otxt",
            "-of", base.path,
            fileURL.path
        ]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()

        let handle = ProcessHandle(process)
        do {
            try process.run()
        } catch {
            return .failure(.launchFailed(error.localizedDescription))
        }

        let exitCode = await withTaskGroup(of: Int32?.self, returning: Int32?.self) { group in
            group.addTask { await waitForExit(handle) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        guard let exitCode else {
            process.terminate()
            DebugLogger.shared.warn("Speech", "whisper timed out after \(Int(timeout))s")
            return .failure(.timedOut)
        }
        guard exitCode == 0 else {
            let detail = stderrText(stderr)
            DebugLogger.shared.warn("Speech", "whisper exited \(exitCode) · \(detail.suffix(400))")
            return .failure(.failed("exit \(exitCode)"))
        }

        let text = ((try? String(contentsOf: textURL, encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        DebugLogger.shared.info("Speech", "whisper transcribed \(text.count) chars")
        return .text(text)
    }

    // MARK: Process helpers

    private static func waitForExit(_ handle: ProcessHandle) async -> Int32 {
        await withCheckedContinuation { continuation in
            handle.process.terminationHandler = { process in
                continuation.resume(returning: process.terminationStatus)
            }
        }
    }

    private static func stderrText(_ pipe: Pipe) -> String {
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// `Process` is not Sendable; the wrapper only carries it into the
    /// termination handler set before `run()`.
    private final class ProcessHandle: @unchecked Sendable {
        let process: Process
        init(_ process: Process) { self.process = process }
    }
}
