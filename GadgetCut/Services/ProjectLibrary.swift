import AppKit
import Foundation

extension Notification.Name {
    /// Posted when a package is saved or removed, so the library window can
    /// refresh without polling the folder.
    static let projectLibraryChanged = Notification.Name("GadgetCut.projectLibraryChanged")
}

// MARK: - ProjectLibrary

/// The managed folder that holds every saved project.
///
/// A project is a `.gadgetcut` package folder inside the library root, the
/// same way a Photoshop document is a `.psd` file: one folder per project with
/// its own media, so opening a project never depends on another one.
struct ProjectLibrary {
    struct Entry: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let title: String
        let updatedAt: Date
        let sceneCount: Int
        let duration: Double
        /// True when the package could not be read (broken or still being written).
        let isReadable: Bool

        var folderName: String {
            url.deletingPathExtension().lastPathComponent
        }
    }

    static let defaultRoot = NSString(string: "~/Documents/GadgetCut").expandingTildeInPath

    var root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL(fileURLWithPath: ProjectLibrary.defaultRoot)
    }

    // MARK: Scanning

    /// Every project package in the library, newest first.
    func entries() -> [Entry] {
        let manager = FileManager.default
        guard let contents = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var result: [Entry] = []
        for url in contents {
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            guard url.pathExtension == "gadgetcut" else { continue }
            result.append(entry(for: url))
        }
        return result.sorted { $0.updatedAt > $1.updatedAt }
    }

    func entry(for url: URL) -> Entry {
        let projectURL = url.appendingPathComponent("project.json")
        let fallbackDate = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date ?? Date.distantPast
        guard FileManager.default.fileExists(atPath: projectURL.path),
              let project = try? ProjectStore().load(from: url) else {
            return Entry(
                url: url,
                title: url.deletingPathExtension().lastPathComponent,
                updatedAt: fallbackDate,
                sceneCount: 0,
                duration: 0,
                isReadable: false
            )
        }
        return Entry(
            url: url,
            title: project.title.isEmpty ? url.deletingPathExtension().lastPathComponent : project.title,
            updatedAt: project.updatedAt,
            sceneCount: project.scenes.count,
            duration: project.totalDuration,
            isReadable: true
        )
    }

    // MARK: Mutations

    /// A free file name for a new project title.
    func url(forTitle title: String) -> URL {
        let name = sanitize(title)
        var candidate = root.appendingPathComponent("\(name).gadgetcut", isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = root.appendingPathComponent("\(name) \(counter).gadgetcut", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    func rename(_ entry: Entry, to title: String) throws -> URL {
        let name = sanitize(title)
        let target = root.appendingPathComponent("\(name).gadgetcut", isDirectory: true)

        // The library card reads the title from project.json, not from the
        // folder name. A folder that already has the requested name still
        // needs the JSON updated.
        if target.standardizedFileURL == entry.url.standardizedFileURL {
            try ProjectStore().updateTitle(name, in: entry.url)
            NotificationCenter.default.post(name: .projectLibraryChanged, object: nil)
            return entry.url
        }

        let destination: URL
        if target.path.compare(
            entry.url.path,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) == .orderedSame {
            // Case-only rename: a direct move is a no-op on a case-insensitive
            // volume, so route through a temporary name.
            let temporary = temporaryURL()
            try FileManager.default.moveItem(at: entry.url, to: temporary)
            do {
                try FileManager.default.moveItem(at: temporary, to: target)
            } catch {
                try? FileManager.default.moveItem(at: temporary, to: entry.url)
                throw error
            }
            destination = target
        } else {
            var counter = 2
            var free = target
            while FileManager.default.fileExists(atPath: free.path) {
                free = root.appendingPathComponent("\(name) \(counter).gadgetcut", isDirectory: true)
                counter += 1
            }
            try FileManager.default.moveItem(at: entry.url, to: free)
            destination = free
        }

        do {
            // Folder name and card title must agree, otherwise the list keeps
            // showing the old title until the next save.
            let folderTitle = destination.deletingPathExtension().lastPathComponent
            try ProjectStore().updateTitle(folderTitle, in: destination)
        } catch {
            let rollback = temporaryURL()
            if (try? FileManager.default.moveItem(at: destination, to: rollback)) != nil {
                try? FileManager.default.moveItem(at: rollback, to: entry.url)
            }
            throw error
        }
        NotificationCenter.default.post(name: .projectLibraryChanged, object: nil)
        return destination
    }

    private func temporaryURL() -> URL {
        root.appendingPathComponent(".rename-\(UUID().uuidString).gadgetcut", isDirectory: true)
    }

    /// Moves the package to the trash. The user can still recover it there.
    func trash(_ entry: Entry) throws {
        try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        NotificationCenter.default.post(name: .projectLibraryChanged, object: nil)
    }

    func reveal(_ entry: Entry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    func revealRoot() {
        createRootIfNeeded()
        NSWorkspace.shared.open(root)
    }

    func createRootIfNeeded() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Keeps a title usable as a folder name.
    func sanitize(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = trimmed.components(separatedBy: invalid).joined(separator: "-")
        let collapsed = cleaned
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? "project" : String(collapsed.prefix(80))
    }
}
