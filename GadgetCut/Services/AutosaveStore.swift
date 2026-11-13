import Foundation

/// Last-project snapshot used for crash/relaunch recovery.
///
/// This is deliberately a single JSON file (not a `.gadgetcut` package): media
/// stays in the shared cache, so autosaving after every edit does not copy
/// images or videos. `ProjectStore` remains the explicit save/open format.
final class AutosaveStore {
    private let fileManager = FileManager.default
    private let fileURL: URL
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
        fileURL = base.appendingPathComponent("project.json")
    }

    func save(_ project: Project) {
        do {
            try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try encoder.encode(project)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            DebugLogger.shared.warn("Store", "autosave failed: \(error.localizedDescription)")
        }
    }

    func load() -> Project? {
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
        try? fileManager.removeItem(at: fileURL)
    }
}
