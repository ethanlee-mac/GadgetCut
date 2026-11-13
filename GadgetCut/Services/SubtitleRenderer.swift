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

    private struct GlyphPath {
        let path: CGPath
        let color: NSColor
        let isKeyword: Bool
    }

    private var cache: [String: Output] = [:]
    private let cacheLimit = 90

    func render(text: String, keyword: String?, style: SubtitleStyle, aspect: Aspect) -> Output? {
        RenderGate.synchronized {
            renderLocked(text: text, keyword: keyword, style: style, aspect: aspect)
        }
    }

    private func renderLocked(text: String, keyword: String?, style: SubtitleStyle, aspect: Aspect) -> Output? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = cacheKey(text: trimmed, keyword: keyword, style: style, aspect: aspect)
        if let cached = cache[key] { return cached }

        let canvasWidth = aspect.pixelSize.width
        let maxWidth = canvasWidth * CGFloat(style.maxWidthRatio)
        var fontSize = CGFloat(style.fontSize)
        let minFont: CGFloat = 30
        var lines: [String] = []

        while fontSize >= minFont {
            lines = balancedLines(trimmed, fontSize: fontSize, maxWidth: maxWidth, maxLines: 2)
            if lines.count <= 2, lines.allSatisfy({ lineWidth($0, fontSize: fontSize) <= maxWidth }) {
                break
            }
            fontSize -= 2
        }
        guard !lines.isEmpty else { return nil }

        let font = NSFont.systemFont(ofSize: fontSize, weight: .black)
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
        if cache.count > cacheLimit { cache.removeAll() }
        cache[key] = output
        return output
    }

    // MARK: Wrapping

    private func balancedLines(_ text: String, fontSize: CGFloat, maxWidth: CGFloat, maxLines: Int) -> [String] {
        if lineWidth(text, fontSize: fontSize) <= maxWidth || maxLines == 1 {
            return [text]
        }
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else {
            return characterWrap(text, fontSize: fontSize, maxWidth: maxWidth, maxLines: maxLines)
        }
        var best: (lines: [String], score: CGFloat)?
        for i in 1..<words.count {
            let left = words[0..<i].joined(separator: " ")
            let right = words[i...].joined(separator: " ")
            let leftWidth = lineWidth(left, fontSize: fontSize)
            let rightWidth = lineWidth(right, fontSize: fontSize)
            guard leftWidth <= maxWidth, rightWidth <= maxWidth else { continue }
            let score = max(leftWidth, rightWidth)
            if best == nil || score < best!.score {
                best = ([left, right], score)
            }
        }
        if let best { return best.lines }
        return characterWrap(text, fontSize: fontSize, maxWidth: maxWidth, maxLines: maxLines)
    }

    private func characterWrap(_ text: String, fontSize: CGFloat, maxWidth: CGFloat, maxLines: Int) -> [String] {
        var lines: [String] = []
        var current = ""
        for character in text {
            let candidate = current + String(character)
            if lineWidth(candidate, fontSize: fontSize) > maxWidth, !current.isEmpty {
                lines.append(current)
                current = String(character)
                if lines.count == maxLines - 1 { break }
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return Array(lines.prefix(maxLines))
    }

    private func lineWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .black)
        return (text as NSString).size(withAttributes: [.font: font]).width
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
