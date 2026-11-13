import Foundation

// MARK: - ProjectStore

/// `.gadgetcut` is a directory package:
/// project.json + media/ + cache/. Paths inside project.json are relative to the package.
final class ProjectStore {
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

    func save(_ project: Project, to url: URL) throws {
        var copy = project
        if fileManager.fileExists(atPath: url.path) {
            // Saves happen through an NSSavePanel confirmation, which is the user's
            // overwrite consent. Keep the write atomic per file.
        } else {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        let mediaDir = url.appendingPathComponent("media", isDirectory: true)
        try fileManager.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        for productIndex in copy.products.indices {
            for mediaIndex in copy.products[productIndex].media.indices {
                guard let localPath = copy.products[productIndex].media[mediaIndex].localPath else { continue }
                let source = URL(fileURLWithPath: localPath)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension
                let name = "\(MediaLibrary.hash(source.path)).\(ext)"
                let destination = mediaDir.appendingPathComponent(name)
                if !fileManager.fileExists(atPath: destination.path) {
                    try fileManager.copyItem(at: source, to: destination)
                }
                copy.products[productIndex].media[mediaIndex].localPath = "media/\(name)"
            }
        }
        if var intro = copy.intro, let localPath = intro.localPath {
            let source = URL(fileURLWithPath: localPath)
            if fileManager.fileExists(atPath: source.path) {
                let name = "intro.\(source.pathExtension)"
                let destination = mediaDir.appendingPathComponent(name)
                if !fileManager.fileExists(atPath: destination.path) {
                    try fileManager.copyItem(at: source, to: destination)
                }
                intro.localPath = "media/\(name)"
                copy.intro = intro
            }
        }
        if var outro = copy.outro, let localPath = outro.localPath {
            let source = URL(fileURLWithPath: localPath)
            if fileManager.fileExists(atPath: source.path) {
                let name = "outro.\(source.pathExtension)"
                let destination = mediaDir.appendingPathComponent(name)
                if !fileManager.fileExists(atPath: destination.path) {
                    try fileManager.copyItem(at: source, to: destination)
                }
                outro.localPath = "media/\(name)"
                copy.outro = outro
            }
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
        for productIndex in project.products.indices {
            for mediaIndex in project.products[productIndex].media.indices {
                guard let path = project.products[productIndex].media[mediaIndex].localPath,
                      !path.hasPrefix("/") else { continue }
                project.products[productIndex].media[mediaIndex].localPath = root.appendingPathComponent(path).path
            }
        }
        return project
    }
}
