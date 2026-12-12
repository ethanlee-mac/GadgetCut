import Foundation

/// Rewrites symbol notation that speech engines misread into plain words before
/// synthesis.
///
/// Qwen3-TTS does not spell a lone `×` as "곱하기"; it expands the Unicode name
/// of the symbol, so "11 × 11 × 5 cm" is read as "곱하기 싸인" (multiplication
/// sign). The script prompts already ask the model for the spoken form, and this
/// keeps older projects, imported scripts and any prompt slip from reaching the
/// engine.
enum SpeechTextNormalizer {
    enum Language {
        case korean
        case english

        /// Maps `TTSService.Configuration.language` ("ko", "en", "en-US") onto
        /// the reading style. Anything that is not English reads as Korean,
        /// which is the app's default narration language.
        init(code: String) {
            self = code.lowercased().hasPrefix("en") ? .english : .korean
        }
    }

    static func normalize(_ text: String, language: String) -> String {
        normalize(text, language: Language(code: language))
    }

    static func normalize(_ text: String, language: Language) -> String {
        guard !text.isEmpty else { return text }
        var result = replaceDimensions(in: text, language: language, parts: 3)
        result = replaceDimensions(in: result, language: language, parts: 2)
        result = replaceTrailingMultiplier(in: result, language: language)
        return result
    }

    // MARK: Patterns

    /// `×` and `✕` stand on their own; a bare `x` only counts when it is spaced,
    /// so model numbers such as "128x64" stay untouched.
    private static let separator = #"(?:\s*[×✕]\s*|\s+[xX]\s+|\s*\*\s*)"#
    private static let number = #"(\d+(?:\.\d+)?)"#
    private static let unit = #"(?:\s*(cm|mm|m|㎝|㎜))?"#

    private static let threePart = try? NSRegularExpression(
        pattern: number + separator + number + separator + number + unit
    )
    private static let twoPart = try? NSRegularExpression(
        pattern: number + separator + number + unit
    )
    private static let multiplier = try? NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*[×✕]\s*(?![\d.])"#
    )

    // MARK: Rewrites

    private static func replaceDimensions(
        in text: String,
        language: Language,
        parts: Int
    ) -> String {
        guard let regex = parts == 3 ? threePart : twoPart else { return text }
        let source = text as NSString
        let matches = regex.matches(
            in: text,
            range: NSRange(location: 0, length: source.length)
        )
        guard !matches.isEmpty else { return text }

        var output = ""
        var cursor = 0
        for match in matches {
            guard match.range.location >= cursor else { continue }
            output += source.substring(with: NSRange(
                location: cursor,
                length: match.range.location - cursor
            ))
            let numbers = (1...parts).map { source.substring(with: match.range(at: $0)) }
            let unitRange = match.range(at: parts + 1)
            let unit = unitRange.location == NSNotFound ? "" : source.substring(with: unitRange)
            output += spoken(numbers: numbers, unit: unit, language: language)
            cursor = match.range.location + match.range.length
        }
        output += source.substring(from: cursor)
        return output
    }

    private static func spoken(numbers: [String], unit: String, language: Language) -> String {
        let canonical = canonicalUnit(unit)
        switch language {
        case .korean:
            let labels = ["가로", "세로", "높이"]
            let suffix = koreanUnit(canonical)
            return zip(numbers, labels)
                .map { "\($1) \($0)\(suffix)" }
                .joined(separator: ", ")
        case .english:
            let labels = numbers.count == 3
                ? ["wide", "deep", "tall"]
                : ["wide", "deep"]
            let suffix = englishUnit(canonical)
            return zip(numbers, labels)
                .map { number, label in "\(number)\(suffix) \(label)" }
                .joined(separator: ", ")
        }
    }

    /// "3× zoom" has no second number, so it is a factor rather than a size.
    private static func replaceTrailingMultiplier(in text: String, language: Language) -> String {
        guard let regex = multiplier else { return text }
        let source = text as NSString
        let matches = regex.matches(
            in: text,
            range: NSRange(location: 0, length: source.length)
        )
        guard !matches.isEmpty else { return text }

        var output = ""
        var cursor = 0
        for match in matches {
            guard match.range.location >= cursor else { continue }
            output += source.substring(with: NSRange(
                location: cursor,
                length: match.range.location - cursor
            ))
            let value = source.substring(with: match.range(at: 1))
            switch language {
            case .korean:
                output += "\(value)배 "
            case .english:
                output += "\(value) times "
            }
            cursor = match.range.location + match.range.length
        }
        output += source.substring(from: cursor)
        return output
    }

    // MARK: Units

    private static func canonicalUnit(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "cm", "㎝": return "cm"
        case "mm", "㎜": return "mm"
        case "m": return "m"
        default: return ""
        }
    }

    private static func koreanUnit(_ canonical: String) -> String {
        switch canonical {
        case "cm": return "센티미터"
        case "mm": return "밀리미터"
        case "m": return "미터"
        default: return ""
        }
    }

    private static func englishUnit(_ canonical: String) -> String {
        switch canonical {
        case "cm": return " centimeters"
        case "mm": return " millimeters"
        case "m": return " meters"
        default: return ""
        }
    }
}
