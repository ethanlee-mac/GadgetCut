import Foundation

// MARK: - SubtitlePreset

/// A named snapshot of the subtitle look for both ratios. Script-tone presets
/// (`StylePreset`) decide how the script is written; this type stores the
/// channel's visual caption style so it can be reused across projects and
/// shared as one JSON file.
struct SubtitlePreset: Codable, Identifiable, Equatable {
    static let schema = "gadgetcut.subtitle-preset.v1"

    var schema: String = SubtitlePreset.schema
    var id: String
    var name: String
    var createdAt: Date
    /// Keyed by `Aspect.rawValue` so the shared JSON stays readable and stable.
    var styles: [String: SubtitleStyle]
    var positions: [String: SubtitlePosition]

    init(
        id: String = UUID().uuidString,
        name: String,
        createdAt: Date = Date(),
        styles: [String: SubtitleStyle],
        positions: [String: SubtitlePosition]
    ) {
        self.schema = Self.schema
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.styles = styles
        self.positions = positions
    }

    init(name: String, subtitle: SubtitleSettings) {
        self.init(
            name: name,
            styles: Dictionary(uniqueKeysWithValues: Aspect.allCases.map {
                ($0.rawValue, subtitle.style(for: $0))
            }),
            positions: Dictionary(uniqueKeysWithValues: Aspect.allCases.map {
                ($0.rawValue, subtitle.position(for: $0))
            })
        )
    }

    func style(for aspect: Aspect) -> SubtitleStyle {
        styles[aspect.rawValue] ?? .preset(StylePreset.pricePunch.id, aspect: aspect)
    }

    func position(for aspect: Aspect) -> SubtitlePosition {
        (positions[aspect.rawValue] ?? aspect.defaultSubtitlePosition).clamped()
    }

    /// Clamps imported values so a hand-edited or third-party file cannot make
    /// the renderer draw a 900px caption or place text off-canvas.
    func sanitized() -> SubtitlePreset? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var copy = self
        copy.name = String(name.prefix(60))
        for aspect in Aspect.allCases {
            var style = style(for: aspect)
            style.fontSize = min(max(style.fontSize, 16), 200)
            style.outlineWidth = min(max(style.outlineWidth, 0), 30)
            style.outlineGap = min(max(style.outlineGap, 0), 20)
            style.shadowRadius = min(max(style.shadowRadius, 0), 40)
            style.shadowOpacity = min(max(style.shadowOpacity, 0), 1)
            style.maxWidthRatio = min(max(style.maxWidthRatio, 0.30), 1.0)
            style.lineHeight = min(max(style.lineHeight, 0.80), 2.0)
            copy.styles[aspect.rawValue] = style
            copy.positions[aspect.rawValue] = position(for: aspect)
        }
        return copy
    }
}

// MARK: - SubtitlePresetStore

/// Persists user styles in Application Support and reads/writes the single-file
/// format used by `공유` / `가져오기`.
final class SubtitlePresetStore {
    enum StoreError: LocalizedError {
        case invalidFormat

        var errorDescription: String? {
            switch self {
            case .invalidFormat: return "Not a GadgetCut subtitle preset file"
            }
        }
    }

    let fileURL: URL

    init(directory: URL = SubtitlePresetStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("subtitle-presets.json")
    }

    func load() -> [SubtitlePreset] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            return try Self.decode(data)
        } catch {
            DebugLogger.shared.warn("Preset", "subtitle preset load failed: \(error.localizedDescription)")
            return []
        }
    }

    func save(_ presets: [SubtitlePreset]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Self.encode(presets).write(to: fileURL, options: .atomic)
    }

    static func encode(_ presets: [SubtitlePreset]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(presets)
    }

    static func decode(_ data: Data) throws -> [SubtitlePreset] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let presets = try decoder.decode([SubtitlePreset].self, from: data)
        return presets.compactMap { $0.sanitized() }
    }

    /// One preset per file for sharing. The array wrapper is kept on disk for
    /// the local store; the shared file is a single object.
    static func encodeShared(_ preset: SubtitlePreset) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(preset)
    }

    static func decodeShared(_ data: Data) throws -> SubtitlePreset {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Point the user at the importer instead of a raw decoding error.
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["schema"] as? String) == SubtitlePreset.schema else {
            throw StoreError.invalidFormat
        }
        let preset = try decoder.decode(SubtitlePreset.self, from: data)
        guard let sanitized = preset.sanitized() else { throw StoreError.invalidFormat }
        return sanitized
    }

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GadgetCut/presets", isDirectory: true)
    }
}