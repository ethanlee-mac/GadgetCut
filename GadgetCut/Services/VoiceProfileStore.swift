import Foundation

// MARK: - VoiceProfileStore

/// App-owned storage for the voice library. Every new profile keeps its pair
/// (`ref.wav` + `ref.txt`) in `tts/voices/{id}`, so deleting a profile can
/// remove exactly one folder. The legacy `voice-ref` pair is referenced in
/// place and never deleted by the app.
enum VoiceProfileStore {
    static let maximumDuration: TimeInterval = VoiceReferenceImporter.maximumDuration

    static var applicationSupportRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GadgetCut", isDirectory: true)
    }

    static var voicesRoot: URL {
        applicationSupportRoot
            .appendingPathComponent("tts", isDirectory: true)
            .appendingPathComponent("voices", isDirectory: true)
    }

    static func directory(for id: UUID) -> URL {
        voicesRoot.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// A profile that has not written its files yet (recording pending). The
    /// recorder/import creates the folder when the reference is promoted.
    static func makeProfile(
        name: String,
        source: VoiceReferenceSource,
        sourceName: String = "",
        script: String = ""
    ) -> VoiceProfile {
        let id = UUID()
        let directory = directory(for: id)
        let audio = directory.appendingPathComponent("ref.wav")
        let text = directory.appendingPathComponent("ref.txt")
        if !script.isEmpty {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? script.write(to: text, atomically: true, encoding: .utf8)
        }
        return VoiceProfile(
            id: id,
            name: name,
            refAudioPath: audio.path,
            refTextPath: text.path,
            speed: 1,
            isFallback: false,
            source: source.rawValue,
            sourceName: sourceName,
            updatedAt: Date().timeIntervalSince1970
        )
    }

    // MARK: Import

    struct ImportResult: Equatable {
        let profile: VoiceProfile
        let duration: TimeInterval
        let sourceURL: URL
    }

    /// Imports one sample into a new profile. Files longer than 20 seconds keep
    /// their first 20 seconds, so a long recording does not need manual trimming
    /// before it can be cloned.
    static func importSample(from url: URL, existingNames: [String]) throws -> ImportResult {
        let name = uniqueName(displayName(for: url), existing: existingNames)
        let id = UUID()
        let directory = directory(for: id)
        let audio = directory.appendingPathComponent("ref.wav")
        let text = directory.appendingPathComponent("ref.txt")
        let duration = try VoiceReferenceImporter.importSample(
            from: url,
            audioDestination: audio,
            textDestination: text,
            script: "",
            trimTo: maximumDuration
        )
        let profile = VoiceProfile(
            id: id,
            name: name,
            refAudioPath: audio.path,
            refTextPath: text.path,
            speed: 1,
            isFallback: false,
            source: VoiceReferenceSource.imported.rawValue,
            sourceName: url.lastPathComponent,
            updatedAt: Date().timeIntervalSince1970
        )
        return ImportResult(profile: profile, duration: duration, sourceURL: url)
    }

    /// `남1 - 멘사가 초등 덧셈에 진땀 (보컬).wav` becomes `남1`. Descriptive
    /// tails after a dash or a parenthetical take are dropped, while a plain
    /// file name is kept as-is.
    static func displayName(for url: URL) -> String {
        var stem = url.deletingPathExtension().lastPathComponent
        for separator in [" - ", " – ", " — "] {
            if let range = stem.range(of: separator) {
                stem = String(stem[..<range.lowerBound])
                break
            }
        }
        if let bracket = stem.firstIndex(where: { "([（【".contains($0) }) {
            stem = String(stem[..<bracket])
        }
        let trimmed = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? url.deletingPathExtension().lastPathComponent : trimmed
    }

    static func uniqueName(_ base: String, existing: [String]) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? "Voice" : trimmed
        let names = Set(existing.map { $0.lowercased() })
        guard names.contains(root.lowercased()) else { return root }
        var index = 2
        while names.contains("\(root) \(index)".lowercased()) {
            index += 1
        }
        return "\(root) \(index)"
    }

    // MARK: Files

    static func audioExists(_ profile: VoiceProfile) -> Bool {
        FileManager.default.fileExists(atPath: profile.refAudioPath)
    }

    static func transcriptExists(_ profile: VoiceProfile) -> Bool {
        FileManager.default.fileExists(atPath: profile.refTextPath)
    }

    static func transcript(for profile: VoiceProfile) -> String {
        (try? String(contentsOf: profile.refTextURL, encoding: .utf8)) ?? ""
    }

    static func writeTranscript(_ text: String, to profile: VoiceProfile) throws {
        try FileManager.default.createDirectory(
            at: profile.refTextURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: profile.refTextURL, atomically: true, encoding: .utf8)
    }

    /// Removes only folders the app created under `tts/voices`. The migrated
    /// legacy profile points at `tts/voice-ref`, so deleting it keeps the files.
    /// A profile that was added but never recorded has no folder; deleting it
    /// is still a success, otherwise the list entry could never be removed.
    static func delete(_ profile: VoiceProfile) throws {
        let target = profile.refAudioURL.deletingLastPathComponent().standardizedFileURL
        let root = voicesRoot.standardizedFileURL
        guard target.path != root.path,
              target.path.hasPrefix(root.path + "/") else { return }
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    static func isManaged(_ profile: VoiceProfile) -> Bool {
        let target = profile.refAudioURL.deletingLastPathComponent().standardizedFileURL
        let root = voicesRoot.standardizedFileURL
        return target.path != root.path && target.path.hasPrefix(root.path + "/")
    }
}
