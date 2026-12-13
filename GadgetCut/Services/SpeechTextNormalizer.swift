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

    /// The spoken words the rules substitute. Settings > Voice exposes these
    /// so a Korean reading of a foreign price can match the channel's habit
    /// ("달러" vs "불") without touching the stored script.
    struct Rules: Equatable {
        var dollar: String = "달러"
        var won: String = "원"
        var euro: String = "유로"
        /// Off keeps "11 × 11 × 5 cm" as written, e.g. for a channel that
        /// wants the engine's own reading.
        var readsDimensions: Bool = true

        static let `default` = Rules()

        /// Folded into the TTS cache key so an edited word re-synthesizes.
        var cacheToken: String {
            "\(dollar)/\(won)/\(euro)/\(readsDimensions ? "dims" : "raw")"
        }

        func spoken(for currency: Currency) -> String {
            switch currency {
            case .dollar: return dollar
            case .won: return won
            case .euro: return euro
            }
        }
    }

    enum Currency {
        case dollar, won, euro
    }

    static func normalize(_ text: String, language: String, rules: Rules = .default) -> String {
        normalize(text, language: Language(code: language), rules: rules)
    }

    static func normalize(_ text: String, language: Language, rules: Rules = .default) -> String {
        guard !text.isEmpty else { return text }
        var result = replaceCurrencies(in: text, language: language, rules: rules)
        result = replaceBrightness(in: result, language: language)
        if rules.readsDimensions {
            result = replaceDimensions(in: result, language: language, parts: 3)
            result = replaceDimensions(in: result, language: language, parts: 2)
            result = replaceTrailingMultiplier(in: result, language: language)
        }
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

    /// Display brightness arrives as `350cd/m²` or `350 cd/m2`. Left alone the
    /// engine spells the letters ("씨디 엠 제곱") or drops the superscript, so
    /// the spec stops sounding like a spec. A nit is the same unit and reads
    /// naturally in both languages.
    private static let brightness = try? NSRegularExpression(
        pattern: #"(\d+(?:[.,]\d+)?)\s*c[dl]\s*/\s*m\s*(?:²|2)?"#,
        options: [.caseInsensitive]
    )

    /// Money may be written as a code (`USD 8.11`), a symbol (`$8.11`) or a
    /// trailing code (`8.11 USD`). Engines otherwise spell the letters out
    /// ("유에스디") or read the decimal as a version number.
    private static let amount = #"(\d[\d,]*(?:\.\d+)?)"#
    private static let moneyPrefix = try? NSRegularExpression(
        pattern: #"(?i:(US\s*\$|USD|KRW|EUR))\s*"# + amount
    )
    private static let moneySymbol = try? NSRegularExpression(
        pattern: #"(?<![A-Za-z])(\$|₩|€)\s*"# + amount
    )
    private static let moneySuffix = try? NSRegularExpression(
        pattern: amount + #"\s*((?i:USD|KRW|EUR))\b"#
    )

    // MARK: Rewrites

    private static func replaceCurrencies(in text: String, language: Language, rules: Rules) -> String {
        var result = replace(in: text, regex: moneyPrefix) { groups in
            spoken(amount: groups[2], token: groups[1], language: language, rules: rules)
        }
        result = replace(in: result, regex: moneySymbol) { groups in
            spoken(amount: groups[2], token: groups[1], language: language, rules: rules)
        }
        result = replace(in: result, regex: moneySuffix) { groups in
            spoken(amount: groups[1], token: groups[2], language: language, rules: rules)
        }
        return result
    }

    private static func replaceBrightness(in text: String, language: Language) -> String {
        replace(in: text, regex: brightness) { groups in
            switch language {
            case .korean: return "\(groups[1])니트"
            case .english: return "\(groups[1]) nits"
            }
        }
    }

    /// Replaces every match, passing the captured groups (`groups[0]` is the
    /// whole match) to `transform`.
    private static func replace(
        in text: String,
        regex: NSRegularExpression?,
        using transform: ([String]) -> String
    ) -> String {
        guard let regex else { return text }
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
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            output += transform(groups)
            cursor = match.range.location + match.range.length
        }
        output += source.substring(from: cursor)
        return output
    }

    private static func spoken(amount: String, token: String, language: Language, rules: Rules) -> String {
        let upper = token.uppercased()
        let currency: String
        if language == .english {
            currency = upper.contains("USD") || token.contains("$")
                ? "dollars"
                : (upper.contains("KRW") || token.contains("₩") ? "won" : "euros")
        } else if upper.contains("USD") || token.contains("$") {
            currency = rules.spoken(for: .dollar)
        } else if upper.contains("KRW") || token.contains("₩") {
            currency = rules.spoken(for: .won)
        } else {
            currency = rules.spoken(for: .euro)
        }
        return "\(amount) \(currency)"
    }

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
