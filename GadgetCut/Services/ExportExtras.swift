import Foundation

// MARK: - ExportExtras

/// Builds the files that ship next to the MP4: an SRT matching the exported
/// timeline, a YouTube-ready description, and the data for a thumbnail frame.
enum ExportExtras {
    struct Chapter: Equatable {
        let start: Double
        let title: String
    }

    // MARK: SRT

    /// One cue per narrated scene. Intro/outro cards draw their own text and
    /// do not use the subtitle renderer, so they are excluded to keep the SRT
    /// in sync with what is actually on screen.
    static func srt(timeline: Timeline) -> String {
        var cues: [(start: Double, end: Double, text: String)] = []
        for timed in timeline.scenes where timed.scene.kind != .intro && timed.scene.kind != .outro {
            let text = timed.scene.captionText
                .replacingOccurrences(of: "\r\n", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !text.isEmpty else { continue }
            cues.append((timed.start, timed.end, text))
        }
        guard !cues.isEmpty else { return "" }

        return cues.enumerated().map { index, cue in
            """
            \(index + 1)
            \(timestamp(cue.start)) --> \(timestamp(cue.end))
            \(cue.text)
            """
        }.joined(separator: "\n\n") + "\n"
    }

    /// `HH:MM:SS,mmm` as required by SubRip.
    static func timestamp(_ seconds: Double) -> String {
        let totalMilliseconds = Int((max(seconds, 0) * 1000).rounded())
        let hours = totalMilliseconds / 3_600_000
        let minutes = (totalMilliseconds % 3_600_000) / 60_000
        let secs = (totalMilliseconds % 60_000) / 1000
        let millis = totalMilliseconds % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, millis)
    }

    // MARK: Description

    /// YouTube description the user can paste as-is: title, hook, price and
    /// market, purchase link before the long text, affiliate disclosure only
    /// when an affiliate link is used, chapters for a Top N roundup, then
    /// hashtags. No app branding is added; the channel name is optional.
    static func description(
        project: Project,
        timeline: Timeline? = nil,
        language: AppLanguage,
        channelName: String = ""
    ) -> String {
        if project.products.count > 1 {
            return roundupDescription(project: project, timeline: timeline, language: language, channelName: channelName)
        }
        let source = project.product?.source
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? source?.resolvedTitle
            ?? ""
        var blocks: [String] = []
        if !title.isEmpty { blocks.append(title) }

        if let hook = hookText(timeline: timeline) {
            blocks.append(hook)
        }

        var facts: [String] = []
        facts.append("\(L10n.string("export.description.price", language: language)): \(source?.resolvedPrice ?? "—")")
        if let marketplace = source?.resolvedMarketplace, !marketplace.isEmpty {
            facts.append("\(L10n.string("export.description.market", language: language)): \(marketplace)")
        }
        blocks.append(facts.joined(separator: "\n"))

        let link = purchaseLink(source: source)
        if let link, !link.isEmpty {
            blocks.append("\(L10n.string("export.description.link", language: language)): \(link)")
            if usesAffiliateLink(source: source) {
                blocks.append(L10n.string("export.description.affiliate", language: language))
            }
        }

        if let raw = source?.description?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            blocks.append(shorten(raw, maxLength: 600))
        }

        // gadgetcut_plan description points the user applied manually. Existing
        // projects have none, so the generated block order is unchanged.
        if let points = project.descriptionDraftPoints, !points.isEmpty {
            blocks.append(points.map { "• \($0)" }.joined(separator: "\n"))
        }

        if let timeline, let chapters = chapterBlock(project: project, timeline: timeline, language: language) {
            blocks.append(chapters)
        }

        let tags = hashtags(source: source, language: language, channelName: channelName)
        if !tags.isEmpty { blocks.append(tags) }

        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// First narrated sentence. Intro/outro cards draw their own text, so the
    /// hook comes from the first real scene.
    private static func hookText(timeline: Timeline?) -> String? {
        guard let timed = timeline?.scenes.first(where: {
            $0.scene.kind != .intro && $0.scene.kind != .outro
        }) else { return nil }
        let text = timed.scene.text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func usesAffiliateLink(source: PickPayload?) -> Bool {
        guard let affiliate = source?.affiliateUrl?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !affiliate.isEmpty
    }

    /// Ranked list for a Top N video: every product gets one numbered line with
/// its price and purchase link, so a viewer can jump to the one they want.
    /// Hashtags are merged and capped instead of repeating one block per item.
    private static func roundupDescription(
        project: Project,
        timeline: Timeline?,
        language: AppLanguage,
        channelName: String
    ) -> String {
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? project.products.first?.source.resolvedTitle
            ?? ""
        var blocks: [String] = []
        if !title.isEmpty { blocks.append(title) }

        if let hook = hookText(timeline: timeline) {
            blocks.append(hook)
        }

        var lines: [String] = []
        var anyAffiliate = false
        for (index, product) in project.products.enumerated() {
            let source = product.source
            var line = "\(index + 1). \(source.resolvedTitle) — \(source.resolvedPrice)"
            if let marketplace = source.resolvedMarketplace.nonEmpty {
                line += " · \(marketplace)"
            }
            if let link = purchaseLink(source: source), !link.isEmpty {
                line += "\n   \(link)"
                if usesAffiliateLink(source: source) { anyAffiliate = true }
            }
            lines.append(line)
        }
        let header = L10n.string("export.description.ranking", language: language)
        blocks.append("\(header)\n\n" + lines.joined(separator: "\n"))
        if anyAffiliate {
            blocks.append(L10n.string("export.description.affiliate", language: language))
        }

        if let timeline, let chapters = chapterBlock(project: project, timeline: timeline, language: language) {
            blocks.append(chapters)
        }

        var seen = Set<String>()
        var tags: [String] = []
        for product in project.products {
            for tag in hashtags(source: product.source, language: language, channelName: channelName).split(separator: " ") {
                let value = String(tag)
                if seen.insert(value).inserted {
                    tags.append(value)
                }
            }
        }
        if !tags.isEmpty {
            blocks.append(tags.prefix(10).joined(separator: " "))
        }

        return blocks.joined(separator: "\n\n") + "\n"
    }

    // MARK: Chapters

    /// YouTube chapters need a 0:00 first entry, at least three entries, and
    /// 10 seconds per chapter. Only Top N videos (3+ products) use them, so a
    /// single review keeps a short description.
    private static func chapterBlock(project: Project, timeline: Timeline, language: AppLanguage) -> String? {
        guard project.products.count >= 3 else { return nil }
        let total = timeline.totalDuration
        guard total >= 30 else { return nil }

        struct Candidate {
            var start: Double
            let title: String
        }
        var candidates: [Candidate] = []

        for product in project.products {
            guard let timed = timeline.scenes.first(where: { $0.scene.productID == product.id }) else { continue }
            let name = product.source.resolvedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            candidates.append(Candidate(start: timed.start, title: shorten(name, maxLength: 70)))
        }
        candidates.sort { $0.start < $1.start }
        // The first chapter must be 0:00. When an intro card precedes the
        // first product, fold it into that product's chapter instead of
        // spending a separate sub-10-second chapter on it.
        if let first = candidates.first, first.start > 0.01 {
            candidates[0].start = 0
        }

        var selected: [Candidate] = []
        for candidate in candidates {
            guard total - candidate.start >= 10 else { continue }
            if let last = selected.last, candidate.start - last.start < 10 { continue }
            selected.append(candidate)
        }
        guard selected.count >= 3 else { return nil }

        let lines = selected.map { "\(chapterTimestamp($0.start)) \($0.title)" }
        return "\(L10n.string("export.description.chapters", language: language))\n\n" + lines.joined(separator: "\n")
    }

    /// `m:ss`, or `h:mm:ss` for videos over an hour.
    static func chapterTimestamp(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Purchase link written into the description. An affiliate link is the
    /// intended destination when the Pick provides one; otherwise the original
    /// marketplace URL is used, then the canonical short `url`.
    static func purchaseLink(source: PickPayload?) -> String? {
        guard let source else { return nil }
        let candidates = [source.affiliateUrl, source.originalUrl, source.url]
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
            .first
    }

    static func hashtags(source: PickPayload?, language: AppLanguage, channelName: String = "") -> String {
        var tags: [String] = []
        if let channelTag = channelHashtag(channelName) {
            tags.append(channelTag)
        }
        if language.resolvedCode == "ko" {
            tags.append(contentsOf: ["#가젯추천", "#테크"])
        } else {
            tags.append(contentsOf: ["#gadgets", "#tech"])
        }
        if let brand = source?.brand?
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(),
           !brand.isEmpty {
            tags.append("#\(brand)")
        }
        return tags.joined(separator: " ")
    }

    /// Turns a channel display name into one hashtag: `My Channel` becomes
    /// `#MyChannel`. Empty input adds no tag, so the app name never appears
    /// unless the user chose it as their channel.
    static func channelHashtag(_ channelName: String) -> String? {
        let tag = channelName
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined()
        return tag.isEmpty ? nil : "#\(tag)"
    }

    /// Cuts at a paragraph, sentence or word boundary so the description does
    /// not stop mid-word.
    private static func shorten(_ text: String, maxLength: Int) -> String {
        guard text.count > maxLength else { return text }
        let cut = String(text.prefix(maxLength))
        if let range = cut.range(of: "\n", options: .backwards) {
            let candidate = String(cut[..<range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.count >= maxLength / 2 { return candidate }
        }
        if let range = cut.range(of: ". ", options: .backwards) {
            let candidate = String(cut[..<range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.count >= maxLength / 2 { return candidate + "." }
        }
        if let range = cut.range(of: " ", options: .backwards) {
            let candidate = String(cut[..<range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.count >= maxLength / 2 { return candidate + "…" }
        }
        return cut
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}