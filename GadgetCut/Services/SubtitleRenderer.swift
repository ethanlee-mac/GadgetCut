import AppKit
import CoreText
import Foundation

// MARK: - SubtitleRenderer

/// Renders burn-in subtitles with an actual outline gap:
/// stroke a wide black band around the glyph outline, punch the gap back out
/// with `.clear`, then fill the glyph. The result is one transparent NSImage
/// whose center is the subtitle block center used by drag/position controls.
final class SubtitleRenderer {
    static let shared = SubtitleRenderer()

    struct Output {
        let image: NSImage
        let size: CGSize
        let fontSize: CGFloat
    }

    struct Layout: Equatable {
        let lines: [String]
        let fontSize: CGFloat
    }

    private struct GlyphPath {
        let path: CGPath
        let color: NSColor
        let isKeyword: Bool
    }

    private var cache: [String: Output] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 90
    private var fontCache: [CGFloat: NSFont] = [:]
    private let fontCacheLimit = 64
    private var layoutCache: [String: Layout] = [:]
    private var layoutOrder: [String] = []
    private let layoutCacheLimit = 128

    func render(text: String, keyword: String?, style: SubtitleStyle, aspect: Aspect) -> Output? {
        RenderGate.synchronized {
            renderLocked(text: text, keyword: keyword, style: style, aspect: aspect)
        }
    }

    /// Exposed for tests: returns the lines that will actually be drawn.
    /// No input text is dropped, even when the font has to go below the
    /// preferred size.
    func layout(text: String, style: SubtitleStyle, aspect: Aspect) -> Layout? {
        RenderGate.synchronized {
            layoutLocked(lines: normalizedLines(text), style: style, aspect: aspect)
        }
    }

    private func renderLocked(text: String, keyword: String?, style: SubtitleStyle, aspect: Aspect) -> Output? {
        let logicalLines = normalizedLines(text)
        guard !logicalLines.isEmpty else { return nil }
        let normalizedText = logicalLines.joined(separator: "\n")
        let key = cacheKey(text: normalizedText, keyword: keyword, style: style, aspect: aspect)
        if let cached = cache[key] {
            touchCacheKey(key)
            return cached
        }
        guard let layout = layoutLocked(lines: logicalLines, style: style, aspect: aspect) else { return nil }

        let fontSize = layout.fontSize
        let lines = layout.lines
        let maxWidth = aspect.pixelSize.width * CGFloat(style.maxWidthRatio)

        let font = font(size: fontSize)
        let lineSpacing = fontSize * CGFloat(max(style.lineHeight, 1.0) - 1.0)
        let lineAttributes = NSMutableParagraphStyle()
        lineAttributes.alignment = .center
        lineAttributes.lineBreakMode = .byClipping
        lineAttributes.lineSpacing = 0

        // Build lines and glyph paths in a y-up coordinate space.
        var built: [(line: CTLine, width: CGFloat, ascent: CGFloat, descent: CGFloat, paths: [GlyphPath])] = []
        for lineText in lines {
            let attributed = NSMutableAttributedString(string: lineText, attributes: [
                .font: font,
                .foregroundColor: NSColor.white,
                .paragraphStyle: lineAttributes
            ])
            if let keyword, !keyword.isEmpty, let range = lineText.range(of: keyword) {
                attributed.addAttribute(.foregroundColor, value: NSColor(hexString: style.keywordHex) ?? .systemYellow, range: NSRange(range, in: lineText))
            }
            let line = CTLineCreateWithAttributedString(attributed)
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            var paths: [GlyphPath] = []
            if let runs = CTLineGetGlyphRuns(line) as? [CTRun] {
                for run in runs {
                    let attributes = CTRunGetAttributes(run) as NSDictionary
                    let runFont = (attributes[kCTFontAttributeName] as? NSFont) ?? font
                    let color = (attributes[kCTForegroundColorAttributeName] as? NSColor) ?? .white
                    let count = CTRunGetGlyphCount(run)
                    guard count > 0 else { continue }
                    var glyphs = [CGGlyph](repeating: 0, count: count)
                    var positions = [CGPoint](repeating: .zero, count: count)
                    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                    for index in 0..<count {
                        guard let path = CTFontCreatePathForGlyph(runFont as CTFont, glyphs[index], nil) else { continue }
                        let placed = CGMutablePath()
                        placed.addPath(path, transform: CGAffineTransform(translationX: positions[index].x, y: positions[index].y))
                        let isKeyword = color != NSColor.white
                        paths.append(GlyphPath(path: placed, color: color, isKeyword: isKeyword))
                    }
                }
            }
            built.append((line, width, ascent, descent, paths))
        }

        // Lay out baselines first, then union the placed ink bounds.
        var baselines: [CGFloat] = []
        var cursor: CGFloat = 0
        for entry in built {
            cursor -= entry.ascent
            baselines.append(cursor)
            cursor -= entry.descent + lineSpacing
        }
        var placedPaths: [CGPath] = []
        var bounds = CGRect.null
        for (entryIndex, entry) in built.enumerated() {
            let lineOriginX = (maxWidth - entry.width) / 2
            let lineOriginY = baselines[entryIndex]
            for glyph in entry.paths {
                let placed = CGMutablePath()
                placed.addPath(glyph.path, transform: CGAffineTransform(translationX: lineOriginX, y: lineOriginY))
                placedPaths.append(placed)
                bounds = bounds.union(placed.boundingBoxOfPath)
            }
        }
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0 else { return nil }

        let outline = CGFloat(style.outlineWidth)
        let gap = CGFloat(style.outlineGap)
        let padding = outline + gap + 6
        let width = Int(ceil(bounds.width + padding * 2))
        let height = Int(ceil(bounds.height + padding * 2))
        guard width > 0, height > 0, width < 6000, height < 1200 else { return nil }

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.setShouldAntialias(true)
        context.setAllowsAntialiasing(true)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.translateBy(x: -bounds.minX + padding, y: -bounds.minY + padding)

        // 1. Wide black outline.
        if outline + gap > 0 {
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth((outline + gap) * 2)
            for path in placedPaths { context.addPath(path) }
            context.strokePath()
        }

        // 2. Punch the gap (transparent) so the background shows through.
        if gap > 0 {
            context.setBlendMode(.clear)
            context.setLineWidth(gap * 2)
            for path in placedPaths { context.addPath(path) }
            context.strokePath()
            context.setBlendMode(.normal)
        }

        // 3. Fill glyphs, keeping keyword color.
        var index = 0
        for entry in built {
            for glyph in entry.paths {
                context.addPath(placedPaths[index])
                context.setFillColor(glyph.color.cgColor)
                context.fillPath()
                index += 1
            }
        }

        guard let cgImage = context.makeImage() else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        let output = Output(image: image, size: CGSize(width: width, height: height), fontSize: fontSize)
        cache[key] = output
        cacheOrder.append(key)
        if cacheOrder.count > cacheLimit {
            let overflow = cacheOrder.count - cacheLimit
            for old in cacheOrder.prefix(overflow) {
                cache.removeValue(forKey: old)
            }
            cacheOrder.removeFirst(overflow)
        }
        return output
    }

    private func touchCacheKey(_ key: String) {
        if let index = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: index)
            cacheOrder.append(key)
        }
    }

    private func font(size: CGFloat) -> NSFont {
        if let cached = fontCache[size] { return cached }
        if fontCache.count >= fontCacheLimit {
            fontCache.removeAll(keepingCapacity: true)
        }
        let font = NSFont.systemFont(ofSize: size, weight: .black)
        fontCache[size] = font
        return font
    }

    // MARK: Layout / wrapping

    /// Shrinks the requested font until the text fits the line budget.
    /// 9:16 gets three lines, 16:9 gets two. Explicit newlines in the script
    /// start a new subtitle line; long hard lines are wrapped further. If the
    /// minimum size still needs more lines, every line is kept instead of
    /// silently truncating the sentence.
    private func layoutLocked(lines logicalLines: [String], style: SubtitleStyle, aspect: Aspect) -> Layout? {
        guard !logicalLines.isEmpty else { return nil }
        // Layout depends only on the text, font size, width ratio and aspect.
        // Keyword/outline changes reuse it instead of re-measuring every word.
        let key = "\(logicalLines.joined(separator: "\n"))|\(style.fontSize)|\(style.maxWidthRatio)|\(aspect.rawValue)"
        if let cached = layoutCache[key] {
            touchLayoutKey(key)
            return cached
        }
        let maxWidth = aspect.pixelSize.width * CGFloat(style.maxWidthRatio)
        let maxLines = aspect == .portrait ? 3 : 2
        let minFont: CGFloat = 28
        var fontSize = max(CGFloat(style.fontSize), minFont)
        var wrapped = wrappedLines(logicalLines, fontSize: fontSize, maxWidth: maxWidth)

        while fontSize > minFont, wrapped.count > maxLines {
            fontSize = max(fontSize - 2, minFont)
            wrapped = wrappedLines(logicalLines, fontSize: fontSize, maxWidth: maxWidth)
        }
        guard !wrapped.isEmpty else { return nil }
        let layout = Layout(lines: wrapped, fontSize: fontSize)
        layoutCache[key] = layout
        layoutOrder.append(key)
        if layoutOrder.count > layoutCacheLimit {
            let overflow = layoutOrder.count - layoutCacheLimit
            for old in layoutOrder.prefix(overflow) {
                layoutCache.removeValue(forKey: old)
            }
            layoutOrder.removeFirst(overflow)
        }
        return layout
    }

    private func touchLayoutKey(_ key: String) {
        if let index = layoutOrder.firstIndex(of: key) {
            layoutOrder.remove(at: index)
            layoutOrder.append(key)
        }
    }

    /// Wraps each hard line independently so a newline typed in the script
    /// editor survives, then never discards characters. A word wider than the
    /// line is split by character; the remaining text continues on the next
    /// line.
    private func wrappedLines(_ logicalLines: [String], fontSize: CGFloat, maxWidth: CGFloat) -> [String] {
        var result: [String] = []
        for line in logicalLines {
            result.append(contentsOf: wrappedLines(line, fontSize: fontSize, maxWidth: maxWidth))
        }
        return result
    }

    private func wrappedLines(_ text: String, fontSize: CGFloat, maxWidth: CGFloat) -> [String] {
        if lineWidth(text, fontSize: fontSize) <= maxWidth {
            return [text]
        }
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !words.isEmpty else { return [text] }

        var lines: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : current + " " + word
            if lineWidth(candidate, fontSize: fontSize) <= maxWidth {
                current = candidate
                continue
            }
            if !current.isEmpty {
                lines.append(current)
                current = ""
            }
            if lineWidth(word, fontSize: fontSize) <= maxWidth {
                current = word
                continue
            }
            var chunk = ""
            for character in word {
                let next = chunk + String(character)
                if lineWidth(next, fontSize: fontSize) > maxWidth, !chunk.isEmpty {
                    lines.append(chunk)
                    chunk = String(character)
                } else {
                    chunk = next
                }
            }
            current = chunk
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    /// Splits on hard newlines and collapses repeated spaces inside each line.
    /// Empty lines are ignored so a stray newline does not create a blank
    /// subtitle row.
    private func normalizedLines(_ text: String) -> [String] {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            }
            .filter { !$0.isEmpty }
    }

    private func lineWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font(size: fontSize)]).width
    }

    private func cacheKey(text: String, keyword: String?, style: SubtitleStyle, aspect: Aspect) -> String {
        "\(text)|\(keyword ?? "")|\(style.fontSize)|\(style.outlineWidth)|\(style.outlineGap)|\(style.maxWidthRatio)|\(style.lineHeight)|\(style.keywordHex)|\(aspect.rawValue)"
    }
}

// MARK: - NSColor hex

extension NSColor {
    convenience init?(hexString: String) {
        var value = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(
            calibratedRed: CGFloat((number >> 16) & 0xFF) / 255,
            green: CGFloat((number >> 8) & 0xFF) / 255,
            blue: CGFloat(number & 0xFF) / 255,
            alpha: 1
        )
    }
}
