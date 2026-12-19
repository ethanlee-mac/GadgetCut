import AppKit
import Foundation

// MARK: - ThumbnailComposer

/// Renders the thumbnail studio posters (1080×1920). Unlike `FrameComposer`
/// this is a static poster: no timeline, no subtitles, and no video readers.
/// The editor previews at a smaller size and passes the same normalized layer
/// coordinates, so what the user drags is what Export writes.
enum ThumbnailComposer {
    static let pixelSize = CGSize(width: 1080, height: 1920)

    static func cgImage(for design: ThumbnailDesign, size: CGSize = pixelSize) -> CGImage? {
        guard size.width > 0, size.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: Int(size.width.rounded()),
                  height: Int(size.height.rounded()),
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }

        // CoreGraphics uses a bottom-left origin; flip once so every layer
        // coordinate can stay top-left like the SwiftUI canvas.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw(design, in: size)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    static func image(for design: ThumbnailDesign, size: CGSize = pixelSize) -> NSImage? {
        guard let cg = cgImage(for: design, size: size) else { return nil }
        return NSImage(cgImage: cg, size: size)
    }

    static func pngData(for design: ThumbnailDesign) -> Data? {
        guard let cg = cgImage(for: design) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    // MARK: Drawing

    private static func draw(_ design: ThumbnailDesign, in size: CGSize) {
        let unit = size.width / pixelSize.width

        drawBackground(design, in: size, unit: unit)
        drawHeadline(design.headline, at: design.headlinePoint, size: size, unit: unit)
        drawPriceBadge(design.priceText, at: design.pricePoint, size: size, unit: unit)
        drawLabelBadge(design.labelText, at: design.labelPoint, size: size, unit: unit)
        drawFrame(design, in: size, unit: unit)
    }

    private static func drawBackground(_ design: ThumbnailDesign, in size: CGSize, unit: CGFloat) {
        let bounds = CGRect(origin: .zero, size: size)

        if let background = ImageStore.image(path: design.backgroundPath) {
            drawFilled(background, in: bounds)
            // Keep type legible over bright product photos.
            fillGradient(
                in: bounds,
                colors: [
                    (NSColor.black.withAlphaComponent(0.62), 0),
                    (NSColor.black.withAlphaComponent(0.18), 0.42),
                    (NSColor.black.withAlphaComponent(0.74), 1)
                ]
            )
        } else {
            fillGradient(
                in: bounds,
                colors: [
                    (NSColor(srgbRed: 0.055, green: 0.047, blue: 0.086, alpha: 1), 0),
                    (NSColor(srgbRed: 0.11, green: 0.075, blue: 0.19, alpha: 1), 0.55),
                    (NSColor(srgbRed: 0.18, green: 0.11, blue: 0.33, alpha: 1), 1)
                ]
            )
            drawGlow(
                center: CGPoint(x: size.width * 0.16, y: size.height * 0.86),
                radius: size.width * 0.62,
                color: NSColor(srgbRed: 0.43, green: 0.37, blue: 0.97, alpha: 0.34)
            )
            drawGlow(
                center: CGPoint(x: size.width * 0.92, y: size.height * 0.12),
                radius: size.width * 0.48,
                color: NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 0.12)
            )
        }

        // A thin inner edge makes the poster feel finished on white feeds.
        let inset = 18 * unit
        let stroke = NSBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            xRadius: 26 * unit,
            yRadius: 26 * unit
        )
        stroke.lineWidth = 2 * unit
        NSColor.white.withAlphaComponent(0.10).setStroke()
        stroke.stroke()
    }

    private static func drawHeadline(_ text: String, at point: ThumbnailPoint, size: CGSize, unit: CGFloat) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        let maxWidth = size.width * 0.86
        let maxHeight = size.height * 0.32
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        var fontSize = 108 * unit
        var attributed = headlineString(clean, fontSize: fontSize, paragraph: paragraph)
        var measured = attributed.boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        while measured.height > maxHeight, fontSize > 52 * unit {
            fontSize -= 4 * unit
            attributed = headlineString(clean, fontSize: fontSize, paragraph: paragraph)
            measured = attributed.boundingRect(
                with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
        }

        let rect = CGRect(
            x: point.x * size.width - maxWidth / 2,
            y: point.y * size.height - measured.height / 2,
            width: maxWidth,
            height: measured.height
        )
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    private static func headlineString(
        _ text: String,
        fontSize: CGFloat,
        paragraph: NSParagraphStyle
    ) -> NSAttributedString {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = fontSize * 0.24
        shadow.shadowOffset = NSSize(width: 0, height: -fontSize * 0.05)
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ])
    }

    private static func drawPriceBadge(_ text: String, at point: ThumbnailPoint, size: CGSize, unit: CGFloat) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let maxWidth = size.width * 0.88

        var fontSize = 92 * unit
        var attributed = badgeString(clean, fontSize: fontSize, color: NSColor(srgbRed: 0.09, green: 0.07, blue: 0.03, alpha: 1))
        var textSize = attributed.size()
        while textSize.width > maxWidth - 80 * unit, fontSize > 48 * unit {
            fontSize -= 4 * unit
            attributed = badgeString(clean, fontSize: fontSize, color: NSColor(srgbRed: 0.09, green: 0.07, blue: 0.03, alpha: 1))
            textSize = attributed.size()
        }

        let paddingX = 48 * unit
        let paddingY = 24 * unit
        let badgeSize = CGSize(
            width: textSize.width + paddingX * 2,
            height: textSize.height + paddingY * 2
        )
        let rect = CGRect(
            x: point.x * size.width - badgeSize.width / 2,
            y: point.y * size.height - badgeSize.height / 2,
            width: badgeSize.width,
            height: badgeSize.height
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 22 * unit
        shadow.shadowOffset = NSSize(width: 0, height: 8 * unit)
        shadow.set()
        NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: badgeSize.height / 2, yRadius: badgeSize.height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()

        attributed.draw(at: CGPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2
        ))
    }

    private static func drawLabelBadge(_ text: String, at point: ThumbnailPoint, size: CGSize, unit: CGFloat) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let maxWidth = size.width * 0.84

        var fontSize = 48 * unit
        var attributed = badgeString(clean, fontSize: fontSize, color: .white)
        var textSize = attributed.size()
        while textSize.width > maxWidth - 56 * unit, fontSize > 28 * unit {
            fontSize -= 2 * unit
            attributed = badgeString(clean, fontSize: fontSize, color: .white)
            textSize = attributed.size()
        }

        let paddingX = 30 * unit
        let paddingY = 16 * unit
        let badgeSize = CGSize(
            width: textSize.width + paddingX * 2,
            height: textSize.height + paddingY * 2
        )
        let rect = CGRect(
            x: point.x * size.width - badgeSize.width / 2,
            y: point.y * size.height - badgeSize.height / 2,
            width: badgeSize.width,
            height: badgeSize.height
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.40)
        shadow.shadowBlurRadius = 16 * unit
        shadow.shadowOffset = NSSize(width: 0, height: 6 * unit)
        shadow.set()
        NSColor(srgbRed: 0.43, green: 0.37, blue: 0.97, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: badgeSize.height / 2, yRadius: badgeSize.height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()

        attributed.draw(at: CGPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2
        ))
    }

    private static func badgeString(_ text: String, fontSize: CGFloat, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: color,
            .kern: fontSize * 0.01
        ])
    }

    private static func drawFrame(_ design: ThumbnailDesign, in size: CGSize, unit: CGFloat) {
        guard let frame = ImageStore.image(path: design.framePath),
              frame.size.width > 0, frame.size.height > 0 else { return }
        let targetWidth = size.width * design.clampedFrameScale
        let targetHeight = targetWidth * frame.size.height / frame.size.width
        let rect = CGRect(
            x: design.framePoint.x * size.width - targetWidth / 2,
            y: design.framePoint.y * size.height - targetHeight / 2,
            width: targetWidth,
            height: targetHeight
        )
        frame.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    // MARK: Primitives

    private static func drawFilled(_ image: NSImage, in rect: CGRect) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let factor = max(rect.width / image.size.width, rect.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * factor, height: image.size.height * factor)
        let target = CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
    }

    private static func fillGradient(in rect: CGRect, colors: [(NSColor, CGFloat)]) {
        let locations = colors.map(\.1)
        let stops = colors.map(\.0)
        guard let gradient = NSGradient(colors: stops, atLocations: locations, colorSpace: .sRGB) else { return }
        gradient.draw(in: rect, angle: -90)
    }

    private static func drawGlow(center: CGPoint, radius: CGFloat, color: NSColor) {
        guard let gradient = NSGradient(
            colors: [color, color.withAlphaComponent(0)],
            atLocations: [0, 1],
            colorSpace: .sRGB
        ) else { return }
        gradient.draw(fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
    }
}
