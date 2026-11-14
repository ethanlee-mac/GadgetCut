import Foundation

// MARK: - PronunciationEntry

/// One TTS-only rewrite. `source` is what appears in the script; `spoken` is
/// what the voice engine receives. Visible captions always keep `source`.
struct PronunciationEntry: Codable, Identifiable, Equatable {
    var source: String
    var spoken: String
    var example: String

    var id: String { source.lowercased() }

    init(source: String, spoken: String, example: String = "") {
        self.source = source
        self.spoken = spoken
        self.example = example
    }

    private enum CodingKeys: String, CodingKey {
        case source, spoken, example
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decode(String.self, forKey: .source)
        spoken = try container.decode(String.self, forKey: .spoken)
        example = try container.decodeIfPresent(String.self, forKey: .example) ?? ""
    }
}

// MARK: - PronunciationDictionary

/// Applied to TTS input only. Entries are user editable and persisted with the
/// rest of `AppSettings`; the built-in list is a starting point, not a locked
/// hard-coded table.
enum PronunciationDictionary {
    /// Bumped when a built-in reading changes so stored settings can update the
    /// old default once without touching user-customized entries.
    static let currentDefaultsVersion = 2

    static let defaults: [PronunciationEntry] = [
        PronunciationEntry(source: "가젯컷", spoken: "가제트 컷", example: "가젯컷"),
        PronunciationEntry(source: "가젯", spoken: "가제트", example: "가젯 충전기"),
        PronunciationEntry(source: "ASOMETECH", spoken: "아소메텍", example: "ASOMETECH 충전 스테이션"),
        PronunciationEntry(source: "UGREEN", spoken: "유그린", example: "UGREEN 케이블"),
        PronunciationEntry(source: "USB-C", spoken: "유에스비 씨", example: "USB-C 케이블"),
        PronunciationEntry(source: "USB", spoken: "유에스비", example: "USB 충전기"),
        PronunciationEntry(source: "PSI", spoken: "피에스아이", example: "100PSI 펌프"),
        PronunciationEntry(source: "TFT", spoken: "티에프티", example: "TFT 디스플레이"),
        PronunciationEntry(source: "LED", spoken: "엘이디", example: "LED 조명"),
        PronunciationEntry(source: "GaN", spoken: "갈륨 나이트라이드", example: "GaN 충전기"),
        PronunciationEntry(source: "MTB", spoken: "엠티비", example: "MTB 자전거"),
        PronunciationEntry(source: "West Biking", spoken: "웨스트 바이킹", example: "West Biking 펌프"),
        PronunciationEntry(source: "Baseus", spoken: "베이스어스", example: "Baseus 충전기"),
        PronunciationEntry(source: "CM", spoken: "센치미터", example: "10CM"),
        PronunciationEntry(source: "140W", spoken: "백사십 와트", example: "140W 충전기"),
        PronunciationEntry(source: "100W", spoken: "백 와트", example: "100W 충전기"),
        PronunciationEntry(source: "65W", spoken: "육십오 와트", example: "65W 충전기"),
        PronunciationEntry(source: "PD 3.1", spoken: "피디 쓰리 포인트 원", example: "PD 3.1")
    ]

    /// Applies one-time updates to built-in readings. Only the exact previous
    /// default pair is rewritten; a user-edited top-level reading survives.
    static func migrate(_ entries: [PronunciationEntry], from version: Int) -> [PronunciationEntry] {
        guard version < 2 else { return entries }
        return entries.map { entry in
            guard entry.source == "가젯컷", entry.spoken == "가제트컷" else { return entry }
            return PronunciationEntry(
                source: entry.source,
                spoken: "가제트 컷",
                example: entry.example
            )
        }
    }

    /// Applies every usable entry, longest source first so `USB-C` wins over
    /// `USB` and `가젯컷` wins over `가젯`. Latin entries use word boundaries
    /// to avoid rewriting `CM` inside an unrelated English word; Korean entries
    /// use plain replacement because Hangul has no equivalent `\b`.
    static func apply(_ text: String, entries: [PronunciationEntry] = defaults) -> String {
        let ordered = entries.enumerated()
            .compactMap { index, entry -> (index: Int, entry: PronunciationEntry)? in
                let source = entry.source.trimmingCharacters(in: .whitespacesAndNewlines)
                let spoken = entry.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !source.isEmpty, !spoken.isEmpty else { return nil }
                return (index, PronunciationEntry(source: source, spoken: spoken, example: entry.example))
            }
            .sorted { lhs, rhs in
                if lhs.entry.source.count != rhs.entry.source.count {
                    return lhs.entry.source.count > rhs.entry.source.count
                }
                return lhs.index < rhs.index
            }

        var result = text
        for item in ordered {
            let entry = item.entry
            if usesWordBoundaries(entry.source) {
                let escaped = NSRegularExpression.escapedPattern(for: entry.source)
                let pattern = boundaryPattern(source: entry.source, escaped: escaped)
                result = result.replacingOccurrences(
                    of: pattern,
                    with: entry.spoken,
                    options: [.regularExpression, .caseInsensitive]
                )
            } else {
                result = result.replacingOccurrences(
                    of: entry.source,
                    with: entry.spoken,
                    options: [.caseInsensitive]
                )
            }
        }
        return result
    }

    private static func usesWordBoundaries(_ source: String) -> Bool {
        guard let first = source.unicodeScalars.first,
              let last = source.unicodeScalars.last else { return false }
        let wordScalars = CharacterSet.alphanumerics
        let ascii = source.unicodeScalars.allSatisfy { $0.isASCII }
        return ascii && wordScalars.contains(first) && wordScalars.contains(last)
    }

    /// Letters at an edge must not be glued to another Latin word (`CM` in
    /// `CMOS`). Digits are allowed next to a letter edge so `10CM` still
    /// becomes `10센치미터`; an entry that ends in a digit blocks both letters
    /// and digits (`PD 3.1` must not match inside `PD 3.10`).
    private static func boundaryPattern(source: String, escaped: String) -> String {
        let letters = CharacterSet.letters
        let first = source.unicodeScalars.first
        let last = source.unicodeScalars.last
        let prefix = first.map(letters.contains) == true ? "(?<![A-Za-z])" : "(?<![A-Za-z0-9])"
        let suffix = last.map(letters.contains) == true ? "(?![A-Za-z])" : "(?![A-Za-z0-9])"
        return prefix + escaped + suffix
    }
}
