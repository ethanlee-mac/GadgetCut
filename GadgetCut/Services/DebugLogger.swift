import Foundation
import os

// MARK: - Log model

enum LogLevel: String, CaseIterable, Codable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
    case perf = "PERF"
    case cache = "CACHE"

    var symbol: String {
        switch self {
        case .info: return "info.circle"
        case .warn: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        case .perf: return "speedometer"
        case .cache: return "internaldrive"
        }
    }
}

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let level: LogLevel
    let tag: String
    let message: String

    private static let lineFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
    private static let lineFormatterLock = NSLock()

    var line: String {
        Self.lineFormatterLock.lock()
        let timestamp = Self.lineFormatter.string(from: date)
        Self.lineFormatterLock.unlock()
        return "\(timestamp) [\(level.rawValue)] [\(tag)] \(message)"
    }
}

// MARK: - DebugLogger

/// App-wide logger. UI reads `entries`; file output is append-only under
/// `~/Library/Logs/GadgetCut/app.log`. Secrets are masked before they hit either sink.
final class DebugLogger: ObservableObject {
    static let shared = DebugLogger()

    /// Shared log file under ~/Library/Logs/GadgetCut/app.log.
    static var logFileURL: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return base.appendingPathComponent("Logs/GadgetCut/app.log")
    }

    @Published private(set) var entries: [LogEntry] = []
    @Published private(set) var errorCount: Int = 0

    private let queue = DispatchQueue(label: "com.borasarang.GadgetCut.logger")
    private let osLog = Logger(subsystem: "com.borasarang.GadgetCut", category: "app")
    private let maxEntries = 600
    private var logURL: URL?

    private init() {
        let fm = FileManager.default
        if let logs = fm.urls(for: .libraryDirectory, in: .userDomainMask).first {
            let dir = logs.appendingPathComponent("Logs/GadgetCut", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            logURL = dir.appendingPathComponent("app.log")
        }
    }

    func log(_ level: LogLevel, _ tag: String, _ message: String) {
        let safe = Self.mask(message)
        let entry = LogEntry(date: Date(), level: level, tag: tag, message: safe)
        osLog.log(level: level == .error ? .error : .info, "[\(tag, privacy: .public)] \(safe, privacy: .public)")
        queue.async { [weak self] in
            guard let self else { return }
            if let url = self.logURL,
               let data = (entry.line + "\n").data(using: .utf8),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else if let url = self.logURL {
                try? (entry.line + "\n").write(to: url, atomically: true, encoding: .utf8)
            }
        }
        DispatchQueue.main.async {
            self.entries.append(entry)
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
            if level == .error { self.errorCount += 1 }
        }
    }

    func info(_ tag: String, _ message: String) { log(.info, tag, message) }
    func warn(_ tag: String, _ message: String) { log(.warn, tag, message) }
    func error(_ tag: String, _ message: String) { log(.error, tag, message) }
    func perf(_ tag: String, _ message: String) { log(.perf, tag, message) }
    func cache(_ tag: String, _ message: String) { log(.cache, tag, message) }

    func clear() {
        entries.removeAll()
        errorCount = 0
        queue.async { [weak self] in
            guard let url = self?.logURL else { return }
            try? "".write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func exportText() -> String {
        entries.map(\.line).joined(separator: "\n")
    }

    private static let maskingRules: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns = [
            (#"sk-[A-Za-z0-9_\-]{6,}"#, "sk-••••••"),
            (#"Bearer\s+[A-Za-z0-9._\-]+"#, "Bearer ••••••"),
            (#"(?i)(api[_-]?key"\s*:\s*")[^"]+"#, "$1••••••")
        ]
        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (regex, replacement)
        }
    }()

    static func mask(_ text: String) -> String {
        var result = text
        for rule in maskingRules {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = rule.regex.stringByReplacingMatches(in: result, range: range, withTemplate: rule.replacement)
        }
        return result
    }
}
