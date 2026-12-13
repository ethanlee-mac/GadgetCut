import Foundation

// MARK: - NarrationText

/// Turns marketplace metadata into short, speakable lines for the offline
/// script. Marketplaces often return spec dumps ("인증서CE 인증서고농도…") in
/// `features`; when a description exists its prose is a safer narration source.
enum NarrationText {
    /// Returns up to `limit` lines, preferring the first sentence of each
    /// description paragraph, then the remaining description sentences, then
    /// cleaned feature bullets. Order is preserved so the first paragraphs
    /// (usually the main selling points) stay first. Lines are shortened to
    /// `maxLength` at a clause or word boundary because a scene sentence is
    /// also a subtitle.
    static func lines(
        features: [String],
        description: String?,
        limit: Int = 3,
        maxLength: Int = 80
    ) -> [String] {
        guard limit > 0 else { return [] }
        let paragraphs = (description ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var ordered: [String] = []
        ordered.append(contentsOf: paragraphs.compactMap { sentences(in: $0).first })
        ordered.append(contentsOf: paragraphs.flatMap { sentences(in: $0) })
        ordered.append(contentsOf: features.flatMap { sentences(in: $0) })

        var seen = Set<String>()
        var result: [String] = []
        for raw in ordered {
            let line = shorten(clean(raw), maxLength: maxLength)
            guard isSpeakable(line) else { continue }
            let key = line.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(line)
            if result.count == limit { break }
        }
        return result
    }

    /// The first comma-separated title segment, capped at a narration-friendly
    /// length. Long marketplace titles otherwise dominate the price scene.
    static func shortTitle(_ title: String, maxLength: Int = 60) -> String {
        let first = title.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? title
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        let cut = String(trimmed.prefix(maxLength))
        if let space = cut.lastIndex(of: " ") {
            return String(cut[..<space])
        }
        return cut
    }

    /// Pulls the first measurable spec out of a product title so the offline
    /// hook can open on a number the viewer can see in the frame ("14.5인치")
    /// instead of on the price. Pure number dumps ("16:4") are skipped because
    /// they do not read as a phrase.
    static func headlineSpec(_ text: String, maxLength: Int = 12) -> String? {
        let tokens = text.split(whereSeparator: {
            $0 == " " || $0 == "," || $0 == "/" || $0 == "|" || $0 == "·"
        })
        for token in tokens {
            let word = String(token).trimmingCharacters(in: CharacterSet(charactersIn: "\"'()[]·…,.;:"))
            guard (2...maxLength).contains(word.count) else { continue }
            guard word.rangeOfCharacter(from: .decimalDigits) != nil else { continue }
            guard word.rangeOfCharacter(from: .letters) != nil else { continue }
            // A number plus a unit is a spec people say out loud. A number with
            // a bare counter ("4개의") is not.
            guard specUnits.contains(where: { word.hasSuffix($0) }) else { continue }
            return word
        }
        return nil
    }

    private static let specUnits = [
        "인치", "cm", "mm", "mAh", "Hz", "GHz", "W", "GB", "TB", "MB",
        "ml", "kg", "g", "L", "p", "K", "°"
    ]

    /// Caps arbitrary narration text (used by the per-scene rewrite) at the
    /// same 80-character subtitle budget, keeping word and clause boundaries.
    static func cap(_ text: String, limit: Int = 80) -> String {
        shorten(clean(text), maxLength: limit)
    }

    /// Picks a short, non-numeric token to highlight in the rewritten sentence.
    /// Numbers, prices and units are skipped because the price scene already
    /// highlights the price itself. Connectors are skipped too: highlighting
    /// "또한" or "and" says nothing about the product.
    static func firstKeyword(_ text: String) -> String? {
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "." || $0 == "!" || $0 == "?" })
        for token in tokens {
            let word = String(token).trimmingCharacters(in: CharacterSet(charactersIn: "\"'()[]·…"))
            guard (2...14).contains(word.count) else { continue }
            guard word.rangeOfCharacter(from: .letters) != nil else { continue }
            guard word.rangeOfCharacter(from: .decimalDigits) == nil else { continue }
            guard !keywordStopwords.contains(word.lowercased()) else { continue }
            return word
        }
        return nil
    }

    /// Words that carry no product meaning when they are highlighted alone.
    private static let keywordStopwords: Set<String> = [
        "또한", "그리고", "게다가", "하지만", "다만", "그러나", "특히", "또는",
        "이", "그", "저", "것", "수", "때", "더", "잘", "매우", "정말", "약",
        "the", "and", "with", "for", "this", "that", "also", "plus", "but",
        "from", "your", "you", "its", "our", "more", "very", "than"
    ]

    /// Short labels for the video overlay (T-059). Marketplace features are
    /// often full sentences or spec dumps, so keep the head of a bullet and
    /// skip anything that cannot be said in `maxLength` characters. Returning
    /// fewer labels is intentional: a bad label is worse than no label.
    static func calloutLabels(
        features: [String],
        limit: Int = 3,
        maxLength: Int = 22
    ) -> [String] {
        guard limit > 0, maxLength > 0 else { return [] }
        var result: [String] = []
        var seen = Set<String>()

        for raw in features {
            var value = clean(raw)
            for separator in [" — ", " – ", " | ", " - ", ": "] {
                if let range = value.range(of: separator) {
                    value = String(value[..<range.lowerBound])
                }
            }
            for separator in [" with ", " for ", " that ", " and "] {
                if let range = value.range(of: separator, options: .caseInsensitive) {
                    value = String(value[..<range.lowerBound])
                }
            }
            // Korean feature bullets usually continue into a verb phrase.
            // Trim the tail only when a meaningful head remains.
            for ending in [
                "해서", "하며", "하고", "되어", "되며", "지원", "가능", "제공",
                "채택", "합니다", "해요", "입니다", "습니다"
            ] {
                if let range = value.range(of: ending) {
                    let head = String(value[..<range.lowerBound])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if head.count >= 4 {
                        value = head
                        break
                    }
                }
            }
            if value.count > maxLength, let comma = value.firstIndex(of: ",") {
                let head = String(value[..<comma])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if head.count >= 4 { value = head }
            }
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: " ,;|·-"))
            guard (4...maxLength).contains(value.count) else { continue }
            guard value.rangeOfCharacter(from: .letters) != nil else { continue }
            let key = value.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(value)
            if result.count == limit { break }
        }
        return result
    }

    // MARK: Helpers

    /// Cuts over-long text at a comma (clause) boundary first, then at a word
    /// boundary. This keeps the spoken line from ending mid-word when the
    /// scene's 80-character subtitle limit is applied later.
    private static func shorten(_ text: String, maxLength: Int) -> String {
        guard maxLength > 0, text.count > maxLength else { return text }
        let cut = String(text.prefix(maxLength))
        if let comma = cut.lastIndex(of: ",") {
            let clause = String(cut[..<comma]).trimmingCharacters(in: .whitespacesAndNewlines)
            if clause.count >= maxLength / 2 {
                return clause
            }
        }
        if let space = cut.lastIndex(of: " ") {
            return String(cut[..<space]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cut
    }

    private static func clean(_ text: String) -> String {
        var value = text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(
            // A list marker is "- item", "1. item" or "2) item". The dot form
            // needs a space after it: "14.5인치" is a screen size, not list
            // numbering, and dropping the "14." made the narration say "5인치".
            of: #"^\s*(?:[-•*–]\s+|\d{1,2}[.)]\s+|\d{1,2}\)\s*)"#,
            with: "",
            options: .regularExpression
        )
        // Marketplace descriptions open paragraphs with a connector. Spoken as
        // a scene it starts with "또한" / "And", which is noise, so drop it.
        value = value.replacingOccurrences(
            of: #"^(?:또한|그리고|게다가|하지만|다만|그러나|특히|also|plus|and|but|however|moreover)[\s,，]*"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        value = value.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " ,;|"))
    }

    private static func isSpeakable(_ text: String) -> Bool {
        guard (8...140).contains(text.count) else { return false }
        guard text.rangeOfCharacter(from: .letters) != nil else { return false }
        guard !text.lowercased().contains("http://"),
              !text.lowercased().contains("https://"),
              !text.lowercased().contains("www.") else { return false }
        // A comma-heavy line is usually a spec list, not narration.
        guard text.filter({ $0 == "," }).count <= 4 else { return false }
        return true
    }

    /// Splits on sentence punctuation followed by a space or the end of the
    /// paragraph. A period inside "PD3.1" is not followed by a space, so it is
    /// kept intact.
    private static func sentences(in text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        var result: [String] = []
        var start = normalized.startIndex
        var index = normalized.startIndex
        while index < normalized.endIndex {
            let character = normalized[index]
            if character == "." || character == "!" || character == "?" {
                let next = normalized.index(after: index)
                let atBoundary = next == normalized.endIndex
                    || normalized[next] == " "
                    || normalized[next] == "\n"
                if atBoundary {
                    let sentence = String(normalized[start..<next])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !sentence.isEmpty { result.append(sentence) }
                    start = next
                }
            }
            index = normalized.index(after: index)
        }
        if start < normalized.endIndex {
            let rest = String(normalized[start...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { result.append(rest) }
        }
        return result
    }
}