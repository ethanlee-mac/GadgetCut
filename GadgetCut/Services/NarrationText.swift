import Foundation

// MARK: - NarrationText

/// Turns marketplace metadata into short, speakable lines for the offline
/// script. Marketplaces often return spec dumps ("인증서CE 인증서고농도…") in
/// `features`; when a description exists its prose is a safer narration source.
enum NarrationText {
    /// Spoken-script budget. Long enough for a natural sentence, so the voice
    /// never sounds clipped. This is what TTS reads.
    static let scriptLimit = 140
    /// Screen-caption budget. A caption has to fit in one or two lines on a
    /// phone, so it is derived from the script rather than written separately.
    static let captionLimit = 80

    /// Returns up to `limit` lines, preferring the first sentence of each
    /// description paragraph, then the remaining description sentences, then
    /// cleaned feature bullets. When the marketplace supplies an AI summary
    /// (`aiSummary`), its measured bullets are tried first: they are already
    /// shaped as benefit + number, which is exactly what a feature scene needs.
    /// Order is preserved so the first paragraphs (usually the main selling
    /// points) stay first. Lines are shortened to `maxLength` at a clause or
    /// word boundary because a scene sentence is also a subtitle.
    static func lines(
        features: [String],
        description: String?,
        summary: [String] = [],
        limit: Int = 3,
        maxLength: Int = NarrationText.scriptLimit
    ) -> [String] {
        guard limit > 0 else { return [] }
        let paragraphs = (description ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var ordered: [String] = []
        ordered.append(contentsOf: summaryBullets(summary))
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

    /// One factual beat lifted from `aiSummary`. `spec` is the measured token
    /// the viewer will hear ("46dB"), `topic` is the short noun phrase next to
    /// it, and `line` is a speakable fallback sentence that keeps the spec.
    /// The LLM prompt gets the same list so scene order follows the summary
    /// instead of accidentally re-telling `features`.
    struct SummaryBeat: Equatable {
        var spec: String
        var topic: String
        var line: String
    }

    /// Builds the beat plan from marketplace AI summaries. Only bullets that
    /// carry a number plus a unit survive: they are what a feature scene can
    /// prove. Seller hype, price and promotion bullets are dropped first.
    static func summaryBeats(_ raw: [String], limit: Int = 5) -> [SummaryBeat] {
        guard limit > 0 else { return [] }
        var beats: [SummaryBeat] = []
        var seenSpecs = Set<String>()
        for bullet in raw {
            guard beats.count < limit else { break }
            let cleaned = collapseSpaces(stripForeignScript(clean(bullet)))
            guard !cleaned.isEmpty, isSummaryFact(cleaned) else { continue }
            guard let spec = specToken(in: cleaned) else { continue }
            guard seenSpecs.insert(spec.lowercased()).inserted else { continue }
            let line = beatLine(in: cleaned, spec: spec)
            guard !line.isEmpty,
                  line.rangeOfCharacter(from: .letters) != nil,
                  !line.lowercased().contains("http") else { continue }
            beats.append(
                SummaryBeat(spec: spec, topic: beatTopic(in: cleaned, spec: spec), line: line)
            )
        }
        return beats
    }

    /// The measured token with its unit and no spaces ("46dB", "34시간").
    static func specToken(in text: String) -> String? {
        guard let range = text.range(
            of: measuredSpecPattern,
            options: [.regularExpression, .caseInsensitive]
        ) else { return nil }
        return String(text[range]).replacingOccurrences(of: " ", with: "")
    }

    private static let measuredSpecPattern = #"\d[\d.,]*\s*(?:인치|시간|분|ms|mah|ghz|mhz|hz|db|nits?|fps|gb|tb|mb|ml|kg|cm|mm|g|l|w|k|p|h|min)\b"#

    /// The cleaned summary bullet, capped so one beat never becomes a
    /// paragraph. It is prompt material, not narration: the model rewrites it
    /// into a spoken line.
    private static func beatLine(in text: String, spec: String) -> String {
        shorten(text, maxLength: 110)
    }

    /// Up to four words after the spec, reduced to a noun phrase: trailing
    /// predicates ("지원합니다", "재생됩니다") and the particle glued to the last
    /// word are dropped so the phrase reads as a headline, not as seller copy.
    private static func beatTopic(in text: String, spec: String) -> String {
        guard let range = text.range(of: spec, options: [.caseInsensitive]) else { return "" }
        var words = text[range.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.·:;!?()[]{}&"))
            .split(separator: " ", omittingEmptySubsequences: true)
            .map(String.init)
        while let last = words.last, isBeatPredicate(last) || beatFillers.contains(last) {
            words.removeLast()
        }
        guard !words.isEmpty else { return "" }
        words[words.count - 1] = stripBeatParticle(words[words.count - 1])
        let joined = words.prefix(4).joined(separator: " ")
        return String(joined.prefix(48))
    }

    /// Spoken narration for one summary beat. The spec leads so the viewer
    /// hears the measured fact in every case. A bullet that already opens with
    /// the spec would otherwise be read back word for word, so that one uses
    /// the noun-phrase topic; the rest keep their clause after a comma.
    static func spokenBeat(_ beat: SummaryBeat) -> String {
        let bullet = beat.line
        let spec = beat.spec
        let startsWithSpec = bullet.lowercased().hasPrefix(spec.lowercased())
        if startsWithSpec, !beat.topic.isEmpty {
            return "\(spec) \(beat.topic)"
        }
        guard let range = bullet.range(of: spec, options: [.caseInsensitive]) else {
            return beat.topic.isEmpty ? spec : "\(spec) \(beat.topic)"
        }
        let tail = bullet[range.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.·:;!?()[]{}&"))
        return tail.isEmpty ? spec : "\(spec), \(tail)"
    }

    /// Screen caption for one summary beat. Narration keeps the clause; the
    /// caption is the stat headline, composed in the opposite order when the
    /// bullet already opens with the spec, so the two never read as one line.
    static func beatCaption(_ beat: SummaryBeat) -> String {
        guard !beat.topic.isEmpty else { return beat.spec }
        if beat.line.lowercased().hasPrefix(beat.spec.lowercased()) {
            return String("\(beat.topic) · \(beat.spec)".prefix(captionLimit))
        }
        return String("\(beat.spec) \(beat.topic)".prefix(captionLimit))
    }

    private static let beatFillers: Set<String> = ["더", "약", "최대", "최소", "단"]

    private static func isBeatPredicate(_ word: String) -> Bool {
        let lower = word.lowercased()
        return lower.hasSuffix("다") || spokenEndings.contains { lower.hasSuffix($0) }
    }

    private static func stripBeatParticle(_ word: String) -> String {
        for suffix in ["으로", "에서", "에게", "을", "를", "은", "는", "이", "가", "의", "도", "만", "와", "과"] {
            if word.hasSuffix(suffix), word.count > suffix.count + 1 {
                return String(word.dropLast(suffix.count))
            }
        }
        return word
    }

    /// Marketplace summaries occasionally carry Chinese or Japanese headings
    /// ("초장续航 34시간"). They are unreadable to TTS, so drop those scalars and
    /// keep Hangul, Latin and numbers.
    private static func stripForeignScript(_ text: String) -> String {
        let filtered = text.unicodeScalars.filter { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
                 0xF900...0xFAFF, 0x20000...0x2FA1F:
                return false
            default:
                return true
            }
        }
        return String(String.UnicodeScalarView(filtered))
    }

    private static func collapseSpaces(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Marketplace summaries are seller-facing marketing copy. Keep only lines
    /// that read as product facts: price, promotion and superlative bullets are
    /// dropped rather than softened, because the price has its own scene and
    /// hype words trip the script quality gate. Bullets that name a number and
    /// a unit move first; they are the strongest feature/proof beats.
    private static func summaryBullets(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        let kept = raw
            .map { collapseSpaces(stripForeignScript(clean($0))) }
            .filter { !$0.isEmpty && isSummaryFact($0) }
            .filter { seen.insert($0.lowercased()).inserted }
        let measured = kept.filter { hasMeasuredSpec($0) }
        let rest = kept.filter { !hasMeasuredSpec($0) }
        return measured + rest
    }

    private static func isSummaryFact(_ text: String) -> Bool {
        let lower = text.lowercased()
        let banned = [
            "할인", "쿠폰", "특가", "세일", "무료 배송", "무료배송", "프로모션", "이벤트",
            "sale", "% off", "discount", "coupon", "free shipping", "limited time", "deal",
            "완벽", "최고", "혁신", "압도", "best", "perfect", "ultimate", "revolutionary",
            "game changer", "must-have"
        ]
        guard !banned.contains(where: { lower.contains($0) }) else { return false }
        let pricePatterns = [
            #"(?:₩|\$|usd|krw|eur)\s*\d"#,
            #"\d[\d,.]*\s*(?:원|위안|달러)"#
        ]
        for pattern in pricePatterns where lower.range(
            of: pattern,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            return false
        }
        return true
    }

    /// A number glued to a unit ("46dB", "34시간", "5.3 Bluetooth" no). Single
    /// letter units need a boundary, otherwise every English "g" would count.
    private static func hasMeasuredSpec(_ text: String) -> Bool {
        text.range(of: measuredSpecPattern, options: [.regularExpression, .caseInsensitive]) != nil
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
        "ml", "kg", "g", "L", "p", "K", "°", "시간", "dB", "nit", "fps"
    ]

    /// Caps arbitrary narration text (used by the per-scene rewrite) at the
    /// spoken-script budget, keeping word and clause boundaries.
    static func cap(_ text: String, limit: Int = NarrationText.scriptLimit) -> String {
        shorten(clean(text), maxLength: limit)
    }

    /// Derives the screen caption from the spoken script. The script is what
    /// the voice says (up to ~140 characters); the caption is what fits on
    /// screen in one or two lines. Leading clauses are kept while they fit, a
    /// clause carrying a number is preferred when the opening is generic, and
    /// a number is never cut from its unit ("350니트" stays whole).
    static func caption(for script: String, limit: Int = NarrationText.captionLimit) -> String {
        let text = clean(script)
        guard !text.isEmpty else { return "" }
        // A caption sits under the frame for a few seconds, so it is never the
        // spoken sentence copied verbatim: the verb ending goes and the clause
        // carrying the number stays. That also keeps script and caption from
        // reading as the same line.
        if let headline = hangulHeadline(from: text), headline != text, headline.count <= limit {
            return headline
        }
        guard text.count > limit else { return text }

        let clauses = clauseSegments(text)
        var picked = ""
        for clause in clauses {
            let candidate = picked.isEmpty ? clause : picked + " " + clause
            guard candidate.count <= limit else { break }
            picked = candidate
        }
        if picked.isEmpty { picked = shorten(text, maxLength: limit) }

        // "이 제품은 정말 좋습니다" is a weak caption when the next clause has
        // the spec the viewer should read.
        if picked.rangeOfCharacter(from: .decimalDigits) == nil,
           let first = clauses.first,
           let detail = clauses.first(where: {
               $0 != first
                   && $0.rangeOfCharacter(from: .decimalDigits) != nil
                   && $0.count <= limit
           }) {
            let combined = first + " " + detail
            picked = combined.count <= limit ? combined : detail
        }

        return picked.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·—-"))
    }

    private static let clauseMarks: Set<Character> = [
        ",", ".", "!", "?", "·", "—", ";", "\n"
    ]

    /// Sentence endings that turn a caption into a spoken line. They are
    /// dropped when they sit alone in a token ("줄어듭니다") and trimmed off a
    /// token that also carries the number ("30.42달러입니다" → "30.42달러").
    private static let spokenEndings = [
        "습니다", "합니다", "됩니다", "입니다", "해요", "돼요", "예요", "에요", "이고", "이며", "지만"
    ]

    /// Endings that follow a number ("30.42달러입니다", "400니트이고"). Only the
    /// ending goes; the digits and their unit stay.
    private static let numberEndings = [
        "입니다", "이에요", "예요", "이고", "이며", "이지만", "이라서", "이다"
    ]

    /// Adverbs that only exist to fill the spoken beat ("바로", "정말"). They
    /// read as noise in a caption that is already short.
    private static let fillerAdverbs: Set<String> = ["바로", "지금", "정말", "매우", "아주", "꽤", "좀"]

    /// Builds the on-screen form of a Korean narration line: the measured
    /// clause without its sentence ending or particle tails.
    /// ("지하철 소음이 46dB만큼 줄어듭니다." → "지하철 소음 46dB")
    ///
    /// Returns nil for non-Korean text and for lines that would collapse to a
    /// single character, so the caller keeps the plain clause behaviour.
    private static func hangulHeadline(from text: String, maxTokens: Int = 5) -> String? {
        guard text.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) else {
            return nil
        }
        let clauses = clauseSegments(text)
        let clause = clauses.first(where: { $0.rangeOfCharacter(from: .decimalDigits) != nil })
            ?? clauses.first
            ?? text
        var tokens = clause
            .split(whereSeparator: { $0 == " " })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".,!?·—;:\"'()[]")) }
            .filter { !$0.isEmpty }
        guard tokens.count > 1 else { return nil }

        // A number keeps its digits; only the spoken ending is trimmed.
        for _ in 0..<2 {
            guard let last = tokens.last,
                  last.rangeOfCharacter(from: .decimalDigits) != nil,
                  let ending = numberEndings.first(where: { last.hasSuffix($0) }),
                  last.count > ending.count else { break }
            tokens[tokens.count - 1] = String(last.dropLast(ending.count))
        }
        // Then peel the verb and filler adverbs off the end.
        for _ in 0..<2 {
            guard let last = tokens.last, tokens.count > 1 else { break }
            guard last.rangeOfCharacter(from: .decimalDigits) == nil else { break }
            if spokenEnding(last) || fillerAdverbs.contains(last) {
                tokens.removeLast()
            } else {
                break
            }
        }
        // Keep the number and what it measures, not the whole opening.
        if let index = specTokenIndex(tokens) {
            tokens = Array(tokens[max(0, index - 3)...])
        }
        let stripped = tokens.map(stripParticleTail).filter { !$0.isEmpty }
        guard !stripped.isEmpty else { return nil }
        let joined = stripped.prefix(maxTokens)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:·—-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.count >= 2 ? joined : nil
    }

    private static func spokenEnding(_ token: String) -> Bool {
        if token.count > 1, token.hasSuffix("다") { return true }
        return spokenEndings.contains(where: { token.hasSuffix($0) })
    }

    /// Index of the token that carries a measured spec ("46dB만큼", "34시간").
    /// Falls back to the first token with a number.
    private static func specTokenIndex(_ tokens: [String]) -> Int? {
        let measured = tokens.firstIndex { token in
            guard token.rangeOfCharacter(from: .decimalDigits) != nil else { return false }
            return specUnits.contains { unit in
                unit.count > 1 ? token.contains(unit) : token.hasSuffix(unit)
            }
        }
        if let measured { return measured }
        return tokens.firstIndex { $0.rangeOfCharacter(from: .decimalDigits) != nil }
    }

    /// Removes the subject/object tail so the caption reads as a label
    /// ("가격은" → "가격", "46dB만큼" → "46dB"). Never shortens a token below
    /// two characters, so short nouns stay intact.
    private static func stripParticleTail(_ token: String) -> String {
        let longParticles = ["에서", "으로", "만큼", "부터", "까지", "처럼", "보다", "에게", "에도", "에는"]
        if let particle = longParticles.first(where: { token.hasSuffix($0) }),
           token.count - particle.count >= 2 {
            return String(token.dropLast(particle.count))
        }
        guard token.rangeOfCharacter(from: .decimalDigits) == nil else { return token }
        let particles: [Character] = ["이", "가", "은", "는", "을", "를", "의", "와", "과", "로", "에"]
        if let last = token.last, particles.contains(last), token.count >= 3 {
            return String(token.dropLast())
        }
        return token
    }

    private static func clauseSegments(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard clauseMarks.contains(character) else { continue }
            // A decimal point or a thousands separator belongs to the number,
            // not to the clause: "30.42달러" and "1,000mAh" stay whole.
            if character == "." || character == ",",
               index > 0, index + 1 < characters.count,
               characters[index - 1].isNumber, characters[index + 1].isNumber {
                continue
            }
            let clause = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clause.isEmpty { result.append(clause) }
            current = ""
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { result.append(rest) }
        return result.isEmpty ? [text] : result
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