import Foundation

/// Last-project snapshot used for crash/relaunch recovery.
///
/// This is deliberately a single JSON file (not a `.gadgetcut` package): media
/// stays in the shared cache, so autosaving after every edit does not copy
/// images or videos. `ProjectStore` remains the explicit save/open format.
final class AutosaveStore: @unchecked Sendable {
    private let fileManager = FileManager.default
    private let lock = NSLock()
    private var fileURL: URL
    private let defaultURL: URL
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(directory: URL? = nil) {
        let base = directory ?? {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            return support.appendingPathComponent("GadgetCut/autosave", isDirectory: true)
        }()
        defaultURL = base.appendingPathComponent("project.json")
        fileURL = defaultURL
    }

    /// Points the snapshot at a project package, so every project keeps its
    /// own recovery file.
    func setTarget(_ url: URL) {
        lock.lock()
        fileURL = url
        lock.unlock()
    }

    /// Back to the shared slot used while a project has no file yet.
    func resetTarget() {
        lock.lock()
        fileURL = defaultURL
        lock.unlock()
    }

    var target: URL {
        lock.lock()
        defer { lock.unlock() }
        return fileURL
    }

    func save(_ project: Project) {
        write(project)
    }

    /// Returns whether the snapshot actually reached disk so the UI can show a
    /// truthful save state instead of a permanent "autosaved" label.
    @discardableResult
    func write(_ project: Project) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        do {
            let destination = fileURL
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try encoder.encode(project)
            try data.write(to: destination, options: .atomic)
            return true
        } catch {
            DebugLogger.shared.warn("Store", "autosave failed: \(error.localizedDescription)")
            return false
        }
    }

    func load() -> Project? {
        lock.lock()
        defer { lock.unlock() }
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            return try decoder.decode(Project.self, from: data)
        } catch {
            DebugLogger.shared.warn("Store", "autosave decode failed: \(error.localizedDescription)")
            return nil
        }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? fileManager.removeItem(at: fileURL)
    }
}
