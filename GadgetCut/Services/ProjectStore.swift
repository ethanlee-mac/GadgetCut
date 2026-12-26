import Foundation

// MARK: - ProjectStore

/// `.gadgetcut` is a directory package:
/// project.json + media/ + cache/. Paths inside project.json are relative to the package.
///
/// The in-memory `Project` always uses absolute paths so preview and export can
/// open files directly. `save` copies external media into `media/` and rewrites
/// those paths to `media/<name>`; `load` turns them back into absolute paths.
final class ProjectStore {
    /// The Pick JSON the project was imported from, kept verbatim in the
    /// package so "restart from source" can rebuild it without the original
    /// file. It is not part of `project.json`: the raw text can be large and
    /// autosave rewrites that file often.
    static let sourcePickFileName = "source.pick.json"

    private let fileManager = FileManager.default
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

    func save(_ project: Project, to url: URL, sourcePick: Data? = nil) throws {
        var copy = project
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        let mediaDir = url.appendingPathComponent("media", isDirectory: true)
        try fileManager.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        // The raw import is written next to project.json. Existing projects
        // without one keep working; their restart action stays unavailable
        // until they are imported again.
        if let sourcePick {
            try sourcePick.write(to: url.appendingPathComponent(Self.sourcePickFileName), options: .atomic)
        }

        for productIndex in copy.products.indices {
            for mediaIndex in copy.products[productIndex].media.indices {
                var asset = copy.products[productIndex].media[mediaIndex]
                try package(&asset, in: mediaDir)
                copy.products[productIndex].media[mediaIndex] = asset
            }
        }
        if var intro = copy.intro {
            try package(&intro, in: mediaDir, prefix: "intro")
            copy.intro = intro
        }
        if var outro = copy.outro {
            try package(&outro, in: mediaDir, prefix: "outro")
            copy.outro = outro
        }
        if var bgm = copy.bgm,
           let packaged = try packagedPath(for: bgm.path, in: mediaDir, prefix: "bgm") {
            bgm.path = packaged
            copy.bgm = bgm
        }
        // The live fields are the active ratio's latest edit. Refresh its
        // snapshot before packaging so a stale one cannot win on the next
        // switch after reopening the package.
        copy.syncActiveAspectSnapshot()
        // Ratios that diverged keep their own intro/outro/BGM. They live in
        // the same media folder; hashed names keep different files apart.
        if var contents = copy.aspectContents {
            for key in Array(contents.keys) {
                guard var content = contents[key] else { continue }
                try package(&content, in: mediaDir, prefix: key)
                contents[key] = content
            }
            copy.aspectContents = contents
        }

        copy.updatedAt = Date()
        let data = try encoder.encode(copy)
        try data.write(to: url.appendingPathComponent("project.json"), options: .atomic)
        DebugLogger.shared.info("Store", "package written · \(copy.products.flatMap(\.media).count) media · \(copy.scenes.count) scenes")
    }

    func load(from url: URL) throws -> Project {
        var isDirectory: ObjCBool = false
        let projectURL: URL
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            projectURL = url.appendingPathComponent("project.json")
        } else {
            projectURL = url
        }
        let data = try Data(contentsOf: projectURL)
        var project = try decoder.decode(Project.self, from: data)
        let root = projectURL.deletingLastPathComponent()

        // Autosave writes `autosave.json` next to `project.json` while the
        // project is open. It is newer than the last explicit save, so loading
        // the package must not silently drop those edits (intro/outro, BGM,
        // subtitles) when the window was closed without pressing Save.
        if let snapshot = autosaveSnapshot(in: root), snapshot.updatedAt > project.updatedAt {
            project = snapshot
            DebugLogger.shared.info("Store", "restored autosave · \(snapshot.title)")
        }

        for productIndex in project.products.indices {
            for mediaIndex in project.products[productIndex].media.indices {
                guard let path = project.products[productIndex].media[mediaIndex].localPath else { continue }
                project.products[productIndex].media[mediaIndex].localPath = absolute(path, root: root)
            }
        }
        if var intro = project.intro, let path = intro.localPath {
            intro.localPath = absolute(path, root: root)
            project.intro = intro
        }
        if var outro = project.outro, let path = outro.localPath {
            outro.localPath = absolute(path, root: root)
            project.outro = outro
        }
        if var bgm = project.bgm {
            bgm.path = absolute(bgm.path, root: root)
            project.bgm = bgm
        }
        if var contents = project.aspectContents {
            for key in Array(contents.keys) {
                guard var content = contents[key] else { continue }
                absolutize(&content, root: root)
                contents[key] = content
            }
            project.aspectContents = contents
        }
        // The live fields hold the active ratio's newest edit; a snapshot
        // written by an earlier switch may lag behind them. Captions are
        // re-derived first so a project saved by an older build shows the
        // current caption rules instead of the narration copied verbatim.
        project.refreshDerivedCaptions()
        project.syncActiveAspectSnapshot()
        return project
    }

    /// Raw Pick JSON stored beside `project.json`, if the project was imported
    /// by a build that keeps it.
    func sourcePickData(in packageURL: URL) -> Data? {
        let url = packageURL.appendingPathComponent(Self.sourcePickFileName)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Renames a project without touching its media. The raw JSON is decoded so
    /// relative `media/...` paths stay relative instead of being rebased.
    func updateTitle(_ title: String, in packageURL: URL) throws {
        let projectURL = packageURL.appendingPathComponent("project.json")
        let data = try Data(contentsOf: projectURL)
        var project = try decoder.decode(Project.self, from: data)
        project.title = title
        // Deliberately no `touch()`: bumping `updatedAt` would make the package
        // look newer than its recovery snapshot and throw away edits that were
        // autosaved since the last explicit save. The snapshot stays the newest
        // copy, so the new name is carried into it as well.
        let updated = try encoder.encode(project)
        try updated.write(to: projectURL, options: .atomic)

        let snapshotURL = packageURL.appendingPathComponent("autosave.json")
        guard fileManager.fileExists(atPath: snapshotURL.path),
              var snapshot = autosaveSnapshot(in: packageURL) else { return }
        snapshot.title = title
        if let encoded = try? encoder.encode(snapshot) {
            try? encoded.write(to: snapshotURL, options: .atomic)
        }
    }

    // MARK: Packaging

    private func package(_ asset: inout MediaAsset, in mediaDir: URL, prefix: String? = nil) throws {
        guard let localPath = asset.localPath,
              let packaged = try packagedPath(for: localPath, in: mediaDir, prefix: prefix) else { return }
        asset.localPath = packaged
    }

    /// Packages the assets of one ratio's snapshot. The prefix carries the
    /// ratio key so 16:9 and 9:16 intros with the same file name stay legible.
    private func package(_ content: inout AspectContent, in mediaDir: URL, prefix: String) throws {
        if var intro = content.intro {
            try package(&intro, in: mediaDir, prefix: "\(prefix)-intro")
            content.intro = intro
        }
        if var outro = content.outro {
            try package(&outro, in: mediaDir, prefix: "\(prefix)-outro")
            content.outro = outro
        }
        if var bgm = content.bgm,
           let packaged = try packagedPath(for: bgm.path, in: mediaDir, prefix: "\(prefix)-bgm") {
            bgm.path = packaged
            content.bgm = bgm
        }
    }

    /// Turns package-relative paths in one ratio's snapshot back into absolute
    /// paths. Absolute paths (autosave snapshots) pass through unchanged.
    private func absolutize(_ content: inout AspectContent, root: URL) {
        if var intro = content.intro, let path = intro.localPath {
            intro.localPath = absolute(path, root: root)
            content.intro = intro
        }
        if var outro = content.outro, let path = outro.localPath {
            outro.localPath = absolute(path, root: root)
            content.outro = outro
        }
        if var bgm = content.bgm {
            bgm.path = absolute(bgm.path, root: root)
            content.bgm = bgm
        }
    }

    /// Returns the package-relative path for `sourcePath`, copying the file when
    /// it lives outside the package. Files that are already inside `media/` are
    /// never copied again, so saving the same project repeatedly does not grow
    /// the package.
    private func packagedPath(for sourcePath: String, in mediaDir: URL, prefix: String?) throws -> String? {
        let source = URL(fileURLWithPath: sourcePath).standardizedFileURL
        let mediaRoot = mediaDir.standardizedFileURL.path
        if source.path.hasPrefix(mediaRoot + "/") {
            // Preserve the relative path under media/ so two assets with the
            // same file name in different subfolders stay distinct.
            let relative = String(source.path.dropFirst(mediaRoot.count + 1))
            return "media/\(relative)"
        }
        guard fileManager.fileExists(atPath: source.path) else { return nil }

        let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension
        let hash = MediaLibrary.hash(source.path)
        let stem = prefix.map { "\($0)-\(hash)" } ?? hash
        let name = "\(stem).\(ext)"
        let destination = mediaDir.appendingPathComponent(name)

        if !fileManager.fileExists(atPath: destination.path) {
            try fileManager.copyItem(at: source, to: destination)
        } else if needsRefresh(source: source, destination: destination) {
            // Copy next to the old file first so a failed copy never removes a
            // good package file. `replaceItemAt` keeps the swap atomic.
            let temporary = mediaDir.appendingPathComponent(".tmp-\(UUID().uuidString).\(ext)")
            defer { try? fileManager.removeItem(at: temporary) }
            try fileManager.copyItem(at: source, to: temporary)
            _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
        }
        return "media/\(name)"
    }

    /// Media downloads reuse the same cache path, so bytes can change while the
    /// file name stays the same. Compare size and modification time instead of
    /// assuming an existing package copy is still current.
    private func needsRefresh(source: URL, destination: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let sourceValues = try? source.resourceValues(forKeys: keys),
              let destinationValues = try? destination.resourceValues(forKeys: keys) else {
            return true
        }
        if let sourceSize = sourceValues.fileSize,
           let destinationSize = destinationValues.fileSize,
           sourceSize != destinationSize {
            return true
        }
        if let sourceDate = sourceValues.contentModificationDate,
           let destinationDate = destinationValues.contentModificationDate,
           abs(sourceDate.timeIntervalSince(destinationDate)) > 1 {
            return true
        }
        return false
    }

    /// Reads the recovery snapshot written by `AutosaveStore` while the
    /// package was open. Media paths in that file are already absolute.
    private func autosaveSnapshot(in root: URL) -> Project? {
        let url = root.appendingPathComponent("autosave.json")
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(Project.self, from: data)
        } catch {
            DebugLogger.shared.warn("Store", "autosave snapshot ignored: \(error.localizedDescription)")
            return nil
        }
    }

    private func absolute(_ path: String, root: URL) -> String {
        guard !path.hasPrefix("/") else { return path }
        return root.appendingPathComponent(path).standardizedFileURL.path
    }
}
