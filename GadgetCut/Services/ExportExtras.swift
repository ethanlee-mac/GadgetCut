import Foundation

// MARK: - ExportExtras

/// Builds the files that ship next to the MP4: an SRT matching the exported
/// timeline, a YouTube-ready description, and the data for a thumbnail frame.
enum ExportExtras {
    // MARK: SRT

    /// One cue per narrated scene. Intro/outro cards draw their own text and
    /// do not use the subtitle renderer, so they are excluded to keep the SRT
    /// in sync with what is actually on screen.
    static func srt(timeline: Timeline) -> String {
        var cues: [(start: Double, end: Double, text: String)] = []
        for timed in timeline.scenes where timed.scene.kind != .intro && timed.scene.kind != .outro {
            let text = timed.scene.text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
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

    /// Title, price, marketplace, the source description, the preferred
    /// purchase link and hashtags, separated by blank lines. This is plain
    /// text the user can paste into YouTube without reformatting.
    static func description(project: Project, language: AppLanguage) -> String {
        if project.products.count > 1 {
            return roundupDescription(project: project, language: language)
        }
        let source = project.product?.source
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? source?.resolvedTitle
            ?? "GadgetCut"
        var blocks: [String] = [title]

        var facts: [String] = []
        facts.append("\(L10n.string("export.description.price", language: language)): \(source?.resolvedPrice ?? "—")")
        if let marketplace = source?.resolvedMarketplace, !marketplace.isEmpty {
            facts.append("\(L10n.string("export.description.market", language: language)): \(marketplace)")
        }
        blocks.append(facts.joined(separator: "\n"))

        if let raw = source?.description?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            blocks.append(shorten(raw, maxLength: 600))
        }

        if let link = purchaseLink(source: source), !link.isEmpty {
            blocks.append("\(L10n.string("export.description.link", language: language)): \(link)")
        }

        let tags = hashtags(source: source, language: language)
        if !tags.isEmpty { blocks.append(tags) }

        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// Ranked list for a Top N video: every product gets one numbered line with
/// its price and purchase link, so a viewer can jump to the one they want.
    /// Hashtags are merged and capped instead of repeating one block per item.
    private static func roundupDescription(project: Project, language: AppLanguage) -> String {
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "GadgetCut"
        var blocks: [String] = [title]

        var lines: [String] = []
        for (index, product) in project.products.enumerated() {
            let source = product.source
            var line = "\(index + 1). \(source.resolvedTitle) — \(source.resolvedPrice)"
            if let marketplace = source.resolvedMarketplace.nonEmpty {
                line += " · \(marketplace)"
            }
            if let link = purchaseLink(source: source), !link.isEmpty {
                line += "\n   \(link)"
            }
            lines.append(line)
        }
        let header = L10n.string("export.description.ranking", language: language)
        blocks.append("\(header)\n\n" + lines.joined(separator: "\n"))

        var seen = Set<String>()
        var tags: [String] = []
        for product in project.products {
            for tag in hashtags(source: product.source, language: language).split(separator: " ") {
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

    static func purchaseLink(source: PickPayload?) -> String? {
        guard let source else { return nil }
        let candidates = [source.affiliateUrl, source.originalUrl, source.url]
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
            .first
    }

    static func hashtags(source: PickPayload?, language: AppLanguage) -> String {
        var tags = ["#GadgetCut"]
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