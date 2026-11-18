import AppKit
import AVFoundation
import CoreImage
import Foundation

// MARK: - Card palette

/// Brand tokens for the intro/outro cards only. The editor UI keeps the dark
/// `Theme` palette; these are the colors that leave the app inside the video.
///
/// Decorative shapes use the saturated brand values. Small text uses the
/// darker variants so it still clears 4.5:1 on the cream card.
enum CardPalette {
    // Hex values are the source of truth for the exported pixels, so build
    // them in sRGB directly instead of converting through Generic RGB.
    static let bg = srgb(0xFBF4EA)
    static let ink = srgb(0x43302B)
    static let sub = srgb(0x6B554C)
    static let ribbon = srgb(0xD9514A)
    static let gold = srgb(0xE9A13B)
    static let muted = srgb(0x7A5C4B)

    /// Text-safe variants of the brand accents.
    static let ribbonText = srgb(0xB5453F)
    static let goldText = srgb(0xA85F0A)

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    /// Text over a user image or video keeps the original dark treatment.
    static let mediaText = NSColor.white
    static let mediaSubText = NSColor.white.withAlphaComponent(0.78)
    static let mediaMutedText = NSColor.white.withAlphaComponent(0.45)
    static let mediaScrim = NSColor.black.withAlphaComponent(0.62)
}

// MARK: - FrameComposer

/// Draws one deterministic frame in the export canvas (1920×1080 / 1080×1920).
///
/// The same class renders static preview canvases at 540p by passing a smaller
/// `size`; every dimension is expressed relative to the 1080p canvas, so layout,
/// caption position, and safe-zone math cannot drift between preview and export.
final class FrameComposer {
    private(set) var project: Project
    private(set) var timeline: Timeline
    let aspect: Aspect
    let language: AppLanguage
    let channelName: String
    let useVideoFrames: Bool
    let drawsSubtitles: Bool
    let counterIndex: Int?
    let counterCount: Int?

    private let canvasSize: CGSize
    private let scale: CGFloat
    private let width: CGFloat
    private let height: CGFloat
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private struct VideoKey: Hashable {
        let assetID: UUID
        let start: Double
    }

    private var videoSources: [VideoKey: VideoSource] = [:]
    private var warnedCardAssets: Set<UUID> = []

    // Text layout is static for a given project/aspect. Export renders thousands
    // of frames, so resolve fonts and line sizes once instead of every frame.
    private var brandCache: NSAttributedString?
    private var badgeCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var priceCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var counterCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var bannerTitleCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var bannerPriceCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var calloutCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var fittedFontCache: [String: (size: CGFloat, fits: Bool)] = [:]

    private let bg = NSColor(hexString: "#0B0B10") ?? .black
    private let elevated = NSColor(hexString: "#1C1C26") ?? .darkGray
    private let accent = NSColor(hexString: "#6D5EF8") ?? .systemIndigo
    private let yellow = NSColor(hexString: "#FFD60A") ?? .systemYellow

    // Overlay graphics are exported pixels, so use explicit sRGB values rather
    // than semantic system colors that change with appearance settings.
    private let bannerRed = NSColor(hexString: "#D9332E") ?? .systemRed
    private let bannerBlue = NSColor(hexString: "#1D6F9E") ?? .systemTeal

    init(
        project: Project,
        aspect: Aspect,
        timeline: Timeline,
        size: CGSize? = nil,
        useVideoFrames: Bool = false,
        language: AppLanguage = .system,
        channelName: String = "",
        drawsSubtitles: Bool = true,
        counterIndex: Int? = nil,
        counterCount: Int? = nil
    ) {
        self.project = project
        self.aspect = aspect
        self.timeline = timeline
        self.language = language
        self.channelName = channelName
        self.useVideoFrames = useVideoFrames
        self.drawsSubtitles = drawsSubtitles
        self.counterIndex = counterIndex
        self.counterCount = counterCount
        let canvas = size ?? aspect.pixelSize
        self.canvasSize = canvas
        self.scale = canvas.width / aspect.pixelSize.width
        self.width = canvas.width
        self.height = canvas.height
    }

    // MARK: Public

    /// Updates editable inputs without discarding decoded video readers.
    /// Preview uses this for caption/position edits while paused.
    func update(project: Project, timeline: Timeline) {
        if project != self.project {
            brandCache = nil
            badgeCache.removeAll()
            priceCache.removeAll()
            counterCache.removeAll()
            fittedFontCache.removeAll()
        }
        self.project = project
        self.timeline = timeline
    }

    func render(at time: Double) -> CGImage? {
        guard let timed = timeline.scene(at: time) else { return nil }
        let local = max(0, min(timed.duration, time - timed.start))
        return render(timed: timed, localTime: local, overall: time)
    }

    func render(timed: TimedScene, localTime: Double, overall: Double) -> CGImage? {
        RenderGate.synchronized {
            guard width > 1, height > 1 else { return nil }
            guard let context = CGContext(
                data: nil,
                width: Int(width.rounded()),
                height: Int(height.rounded()),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return nil }

            context.setShouldAntialias(true)
            context.setFillColor(bg.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.translateBy(x: 0, y: height)
            context.scaleBy(x: 1, y: -1)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)

            draw(timed: timed, localTime: localTime, overall: overall, context: context)

            NSGraphicsContext.restoreGraphicsState()
            return context.makeImage()
        }
    }

    // MARK: Scene dispatch

    private func draw(timed: TimedScene, localTime: Double, overall: Double, context: CGContext) {
        let scene = timed.scene
        let index = timeline.scenes.firstIndex(where: { $0.id == timed.id }) ?? 0
        let transition = scene.transition.duration
        let progress = max(0, min(1, localTime / max(timed.duration, 0.001)))

        if index > 0, transition > 0, localTime < transition {
            let previous = timeline.scenes[index - 1]
            drawContent(previous, localTime: max(0, previous.duration - 0.001), overall: overall)
            let alpha = CGFloat(max(0, min(1, localTime / transition)))
            context.setAlpha(alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawContent(timed, localTime: localTime, overall: overall)
            context.endTransparencyLayer()
            context.setAlpha(1)
        } else {
            drawContent(timed, localTime: localTime, overall: overall)
        }

        if scene.kind != .intro, scene.kind != .outro {
            if drawsSubtitles {
                drawSubtitle(scene, localTime: localTime, duration: timed.duration)
            }
            if (project.overlay ?? OverlaySettings.minimalDefault).showsCounter {
                drawCounter(index: counterIndex ?? index, count: counterCount ?? timeline.scenes.count)
            }
        }
        drawProgress(overall: overall, card: scene.kind == .intro || scene.kind == .outro)
        pruneVideoSources(keep: index, previous: index > 0 && localTime < transition)
        _ = progress
    }

    private func drawContent(_ timed: TimedScene, localTime: Double, overall: Double) {
        switch timed.scene.kind {
        case .intro:
            drawIntro(timed: timed, localTime: localTime)
        case .outro:
            drawOutro(timed: timed, localTime: localTime)
        default:
            drawProductScene(timed: timed, localTime: localTime, overall: overall)
        }
    }

    // MARK: Product scene

    private func drawProductScene(timed: TimedScene, localTime: Double, overall: Double) {
        let scene = timed.scene
        let product = product(for: scene)
        let asset = mediaAsset(for: scene)
        let progress = max(0, min(1, localTime / max(timed.duration, 0.001)))
        let hero = heroImage(for: asset, scene: scene, localTime: localTime, progress: progress)

        if scene.motion != .none || asset?.kind == .image {
            if let asset, asset.kind == .image, let image = ImageStore.image(path: asset.localPath) {
                drawBackground(image, key: asset.localPath ?? "")
            } else {
                drawGradientBackground()
            }
            fill(NSColor.black.withAlphaComponent(0.55))
        } else {
            drawGradientBackground()
        }

        // The closing CTA belongs to the whole roundup, not to the last item,
        // so it shows the project title instead of one product's name.
        let labelProduct = scene.kind == .cta ? nil : product
        let overlay = project.overlay ?? OverlaySettings.minimalDefault
        if overlay.style == .banner {
            // Hero first: the banner and callouts must stay legible when a
            // large imageScale pushes the product card toward the top.
            if let hero {
                drawHero(
                    hero,
                    progress: scene.motion == .none ? 0 : progress,
                    imageScale: scene.imageScaleValue
                )
            }
            let bottom = drawBanner(product: labelProduct, overlay: overlay)
            if let labelProduct {
                drawCallouts(
                    product: labelProduct,
                    overlay: overlay,
                    top: bottom + 16 * scale
                )
            }
        } else {
            drawBrandRow(product: product)
            drawTitle(product: labelProduct)
            drawPricePill(product: labelProduct)
            if let hero {
                drawHero(
                    hero,
                    progress: scene.motion == .none ? 0 : progress,
                    imageScale: scene.imageScaleValue
                )
            }
        }
    }

    private var isPortrait: Bool { height > width }
    private var margin: CGFloat { (isPortrait ? 60 : 96) * scale }

    private func heroImage(for asset: MediaAsset?, scene: Scene, localTime: Double, progress: Double) -> NSImage? {
        guard let asset else { return nil }
        if asset.kind == .video {
            guard useVideoFrames else { return ImageStore.videoThumbnail(path: asset.localPath) }
            let start = scene.clampedMediaStart(for: asset)
            return videoSource(for: asset, start: start)?.image(at: localTime)
        }
        return ImageStore.image(path: asset.localPath)
    }

    private func drawBackground(_ image: NSImage, key: String) {
        if let blurred = ImageStore.blurred(image, key: key, scale: scale) {
            drawFilled(blurred, in: CGRect(x: 0, y: 0, width: width, height: height), scale: 1.0, fraction: 0.55)
        }
    }

    private func drawGradientBackground() {
        let colors = [elevated.cgColor, bg.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            NSGraphicsContext.current?.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: width, y: height),
                options: []
            )
        } else {
            fill(bg)
        }
    }

    private func drawBrandRow(product: Product?) {
        let brandText = channelName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !brandText.isEmpty {
            let brand: NSAttributedString
            if let cached = brandCache {
                brand = cached
            } else {
                brand = NSAttributedString(string: brandText, attributes: [
                    .font: NSFont.systemFont(ofSize: 20 * scale, weight: .heavy),
                    .foregroundColor: accent.withAlphaComponent(0.95),
                    .kern: 3 * scale
                ])
                brandCache = brand
            }
            brand.draw(at: NSPoint(x: margin, y: (isPortrait ? 62 : 46) * scale))
        }

        let cacheKey = product?.id.uuidString ?? "none"
        let badge: (text: NSAttributedString, size: CGSize)
        if let cached = badgeCache[cacheKey] {
            badge = cached
        } else {
            let market = product?.source.resolvedMarketplace ?? "PICK"
            var line = market
            if let rating = product?.source.rating, !rating.isEmpty {
                line += " · ★ \(rating)"
            }
            let attributed = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: 16 * scale, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.55)
            ])
            badge = (attributed, attributed.size())
            badgeCache[cacheKey] = badge
        }
        badge.text.draw(at: NSPoint(x: width - margin - badge.size.width, y: (isPortrait ? 64 : 48) * scale))
    }

    private func drawTitle(product: Product?) {
        let headline = project.products.count > 1
            ? (product?.source.resolvedTitle ?? project.title)
            : project.title
        let titleWidth = isPortrait ? width - margin * 2 : width - margin * 2 - 360 * scale
        let rect = CGRect(
            x: margin,
            y: (isPortrait ? 132 : 86) * scale,
            width: titleWidth,
            height: (isPortrait ? 132 : 96) * scale
        )
        drawFittedText(
            headline,
            in: rect,
            maxFont: (isPortrait ? 44 : 34) * scale,
            minFont: 18 * scale,
            weight: .semibold,
            color: NSColor.white.withAlphaComponent(0.92),
            alignment: .left,
            maxLines: 2,
            shadow: true
        )
    }

    private func drawPricePill(product: Product?) {
        let cacheKey = product?.id.uuidString ?? "none"
        let price: (text: NSAttributedString, size: CGSize)
        if let cached = priceCache[cacheKey] {
            price = cached
        } else {
            let text = product?.source.resolvedPrice
                ?? (project.products.count > 1 ? cardSubline : "—")
            let attributed = NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: (isPortrait ? 24 : 22) * scale, weight: .bold),
                .foregroundColor: yellow
            ])
            price = (attributed, attributed.size())
            priceCache[cacheKey] = price
        }
        let pillWidth = min(price.size.width + 32 * scale, width - margin * 2)
        let pillHeight = (isPortrait ? 46 : 40) * scale
        let originX = isPortrait ? margin : width - margin - max(pillWidth, 320 * scale)
        let rect = CGRect(x: originX, y: (isPortrait ? 306 : 80) * scale, width: max(pillWidth, 1), height: pillHeight)
        let path = NSBezierPath(roundedRect: rect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
        NSColor.black.withAlphaComponent(0.5).setFill()
        path.fill()
        yellow.withAlphaComponent(0.55).setStroke()
        path.lineWidth = max(1, scale)
        path.stroke()
        price.text.draw(
            at: NSPoint(x: rect.midX - price.size.width / 2, y: rect.midY - price.size.height / 2)
        )
    }

    // MARK: Information banner (Direct Way style)

    /// Draws the rank badge, title banner and price strip. Returns the bottom
    /// edge so callouts can stack underneath without guessing the height.
    @discardableResult
    private func drawBanner(product: Product?, overlay: OverlaySettings) -> CGFloat {
        let top = (isPortrait ? 96 : 48) * scale
        let badgeSide = (isPortrait ? 84 : 76) * scale
        let rank = overlay.showsRank ? rankNumber(for: product) : nil
        var cursorX = margin

        if let rank {
            let rect = CGRect(x: cursorX, y: top, width: badgeSide, height: badgeSide)
            bannerRed.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8 * scale, yRadius: 8 * scale).fill()
            let number = NSAttributedString(string: "\(rank)", attributes: [
                .font: NSFont.systemFont(ofSize: (isPortrait ? 46 : 42) * scale, weight: .heavy),
                .foregroundColor: NSColor.white
            ])
            let size = number.size()
            number.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            cursorX = rect.maxX + 10 * scale
        }

        let title = product?.source.resolvedTitle ?? project.title
        let titleFontSize = (isPortrait ? 40 : 36) * scale
        let titleKey = "title|\(title)|\(Int(titleFontSize))"
        let titleText: (text: NSAttributedString, size: CGSize)
        if let cached = bannerTitleCache[titleKey] {
            titleText = cached
        } else {
            let attributed = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: titleFontSize, weight: .heavy),
                .foregroundColor: NSColor.white.withAlphaComponent(0.95)
            ])
            titleText = (attributed, attributed.size())
            bannerTitleCache[titleKey] = titleText
        }

        let padding: CGFloat = 18 * scale
        let maxTitleWidth = width - cursorX - margin
        let bannerWidth = max(0, min(titleText.size.width + padding * 2, maxTitleWidth))
        var bottom = top + badgeSide

        if bannerWidth > padding * 2 {
            let rect = CGRect(x: cursorX, y: top, width: bannerWidth, height: badgeSide)
            let path = NSBezierPath(roundedRect: rect, xRadius: 10 * scale, yRadius: 10 * scale)
            NSColor.black.withAlphaComponent(0.78).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.85).setStroke()
            path.lineWidth = max(2, 2 * scale)
            path.stroke()
            drawFittedText(
                title,
                in: rect.insetBy(dx: padding, dy: 9 * scale),
                maxFont: titleFontSize,
                minFont: 18 * scale,
                weight: .heavy,
                color: NSColor.white.withAlphaComponent(0.95),
                alignment: .left,
                maxLines: 1,
                shadow: false
            )
        }

        guard overlay.showsPrice,
              let product,
              let line = overlay.priceLine(for: product.source.resolvedPrice)
        else { return bottom }

        let priceFontSize = (isPortrait ? 26 : 24) * scale
        let priceKey = "price|\(line)|\(Int(priceFontSize))"
        let priceText: (text: NSAttributedString, size: CGSize)
        if let cached = bannerPriceCache[priceKey] {
            priceText = cached
        } else {
            let attributed = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: priceFontSize, weight: .bold),
                .foregroundColor: NSColor.white
            ])
            priceText = (attributed, attributed.size())
            bannerPriceCache[priceKey] = priceText
        }

        let stripHeight = (isPortrait ? 48 : 44) * scale
        let stripPadding: CGFloat = 14 * scale
        let stripWidth = min(priceText.size.width + stripPadding * 2, width - margin * 2)
        let strip = CGRect(
            x: margin,
            y: bottom + 8 * scale,
            width: max(stripWidth, stripPadding * 2),
            height: stripHeight
        )
        bannerBlue.setFill()
        NSBezierPath(rect: strip).fill()
        priceText.text.draw(
            at: NSPoint(
                x: strip.minX + stripPadding,
                y: strip.midY - priceText.size.height / 2
            )
        )
        bottom = strip.maxY
        return bottom
    }

    private func rankNumber(for product: Product?) -> Int? {
        guard project.products.count > 1,
              let product,
              let index = project.products.firstIndex(where: { $0.id == product.id })
        else { return nil }
        return index + 1
    }

    private func drawCallouts(product: Product, overlay: OverlaySettings, top: CGFloat) {
        guard overlay.showsCallouts else { return }
        let labels = NarrationText.calloutLabels(features: product.source.features, limit: 3)
        guard !labels.isEmpty else { return }

        let fontSize = 15 * scale
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let rowHeight = 36 * scale
        let iconSide = 24 * scale
        let padding: CGFloat = 12 * scale
        let iconGap: CGFloat = 6 * scale
        let gap: CGFloat = 8 * scale
        let maxTextWidth = 180 * scale

        struct Callout {
            let label: String
            let text: NSAttributedString
            let width: CGFloat
        }

        let items: [Callout] = labels.map { label in
            let key = "callout|\(label)|\(Int(fontSize))"
            let attributed: NSAttributedString
            if let cached = calloutCache[key] {
                attributed = cached.text
            } else {
                let string = NSAttributedString(string: label, attributes: [
                    .font: font,
                    .foregroundColor: NSColor.white.withAlphaComponent(0.92)
                ])
                calloutCache[key] = (string, string.size())
                attributed = string
            }
            let textWidth = min(attributed.size().width, maxTextWidth)
            let width = padding * 2 + iconSide + iconGap + textWidth
            return Callout(label: label, text: attributed, width: width)
        }

        // Left column under the price strip, matching the reference: the right
        // side of the frame is reserved for the product card.
        var cursorX = margin

        for item in items {
            let rect = CGRect(x: cursorX, y: top, width: item.width, height: rowHeight)
            NSColor.black.withAlphaComponent(0.38).setFill()
            NSBezierPath(roundedRect: rect, xRadius: rowHeight / 2, yRadius: rowHeight / 2).fill()

            let circle = CGRect(
                x: rect.minX + padding,
                y: rect.midY - iconSide / 2,
                width: iconSide,
                height: iconSide
            )
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSBezierPath(ovalIn: circle).fill()
            let check = NSBezierPath()
            check.move(to: CGPoint(x: circle.minX + circle.width * 0.28, y: circle.midY))
            check.line(to: CGPoint(x: circle.minX + circle.width * 0.44, y: circle.midY + circle.height * 0.18))
            check.line(to: CGPoint(x: circle.minX + circle.width * 0.74, y: circle.midY - circle.height * 0.18))
            check.lineWidth = max(1.5, 2 * scale)
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor.white.withAlphaComponent(0.9).setStroke()
            check.stroke()

            let textWidth = rect.width - padding * 2 - iconSide - iconGap
            drawFittedText(
                item.label,
                in: CGRect(
                    x: circle.maxX + iconGap,
                    y: rect.minY + 6 * scale,
                    width: textWidth,
                    height: rect.height - 12 * scale
                ),
                maxFont: fontSize,
                minFont: 10 * scale,
                weight: .semibold,
                color: NSColor.white.withAlphaComponent(0.92),
                alignment: .left,
                maxLines: 1,
                shadow: false
            )
            cursorX = rect.maxX + gap
        }
    }

    private func drawHero(_ image: NSImage, progress: Double, imageScale: Double = 1.0) {
        let baseWidth = isPortrait ? width - margin * 2 : width - margin * 2 - 200 * scale
        let baseHeight: CGFloat = (isPortrait ? 760 : 560) * scale
        // Let the user grow the product card, but never past the stage margins.
        let maxWidth = min(baseWidth * CGFloat(imageScale), width - margin * 2)
        let maxHeight = min(baseHeight * CGFloat(imageScale), height - margin * 2)
        let source = image.size
        guard source.width > 0, source.height > 0 else { return }
        let factor = min(maxWidth / source.width, maxHeight / source.height)
        let cardWidth = source.width * factor
        let cardHeight = source.height * factor
        let rect = CGRect(
            x: (width - cardWidth) / 2,
            y: (isPortrait ? 900 : 500) * scale - cardHeight / 2,
            width: cardWidth,
            height: cardHeight
        )
        let radius = 26 * scale

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
        shadow.shadowBlurRadius = 38 * scale
        shadow.shadowOffset = NSSize(width: 0, height: 16 * scale)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        elevated.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        drawFilled(image, in: rect, scale: 1.0 + 0.07 * max(0, min(1, progress)), fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.12).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        border.lineWidth = max(1, scale)
        border.stroke()
    }

    // MARK: Subtitle / HUD

    private func drawSubtitle(_ scene: Scene, localTime: Double, duration: Double) {
        let style = project.subtitle.style(for: aspect)
        let text: String
        if project.subtitle.wordByWord {
            text = CaptionChunker.caption(
                text: scene.text,
                progress: localTime / max(duration, 0.001),
                wordsPerChunk: project.subtitle.wordsPerCaption
            )
        } else {
            text = scene.text
        }
        guard let output = SubtitleRenderer.shared.render(
            text: text,
            keyword: scene.keyword,
            style: style,
            aspect: aspect
        ) else { return }
        let position = project.subtitle.position(for: aspect)
        let displayWidth = output.size.width * scale
        let displayHeight = output.size.height * scale
        let rect = CGRect(
            x: width * position.x - displayWidth / 2,
            y: height * position.y - displayHeight / 2,
            width: displayWidth,
            height: displayHeight
        )
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(style.shadowOpacity)
        shadow.shadowBlurRadius = style.shadowRadius * scale
        shadow.shadowOffset = NSSize(width: 0, height: 3 * scale)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        output.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCounter(index: Int, count: Int) {
        let key = "\(index)/\(count)"
        let counter: (text: NSAttributedString, size: CGSize)
        if let cached = counterCache[key] {
            counter = cached
        } else {
            let text = String(format: "%02d / %02d", index + 1, max(count, 1))
            let attributed = NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 15 * scale, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.42),
                .kern: 1 * scale
            ])
            counter = (attributed, attributed.size())
            counterCache[key] = counter
        }
        // Top-right, under the marketplace badge. The bottom is reserved for
        // the subtitle block, which can reach the counter when the caption is
        // dragged low (the old position put the counter behind the text).
        let y = (isPortrait ? 96 : 76) * scale
        counter.text.draw(at: NSPoint(x: width - margin - counter.size.width, y: y))
    }

    private func drawProgress(overall: Double, card: Bool) {
        let progress = max(0, min(1, overall / max(timeline.totalDuration, 0.001)))
        let barHeight = max(2, 3 * scale)
        let y = height - barHeight
        let track = card ? CardPalette.ribbon.withAlphaComponent(0.18) : NSColor.white.withAlphaComponent(0.10)
        let fill = card ? CardPalette.ribbon : accent
        track.setFill()
        NSBezierPath(rect: CGRect(x: 0, y: y, width: width, height: barHeight)).fill()
        fill.setFill()
        NSBezierPath(rect: CGRect(x: 0, y: y, width: width * progress, height: barHeight)).fill()
    }

    // MARK: Intro / outro

    private func drawIntro(timed: TimedScene, localTime: Double) {
        let style = drawCardBackground(asset: project.intro, localTime: localTime)
        let kicker = L10n.string("export.intro.kicker", language: language)
        drawCard(
            kicker: kicker.uppercased(),
            headline: project.title,
            subline: cardSubline,
            detail: nil,
            style: style
        )
    }

    private func drawOutro(timed: TimedScene, localTime: Double) {
        let style = drawCardBackground(asset: project.outro, localTime: localTime)
        drawCard(
            kicker: channelKicker,
            headline: L10n.string("export.outro.thanks", language: language),
            subline: cardSubline,
            detail: L10n.string("export.outro.cta", language: language),
            style: style
        )
    }

    /// Channel name shown on the outro card. Empty when the user has not set
    /// one, so no app branding leaks into the video.
    private var channelKicker: String {
        channelName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private var cardSubline: String {
        guard project.products.count > 1 else {
            return project.product?.source.resolvedPrice ?? ""
        }
        return L10n.string("export.card.products", language: language)
            .replacingOccurrences(of: "{n}", with: "\(project.products.count)")
    }

    private enum CardBackground {
        /// No user media: flat cream brand card with brown text.
        case cream
        /// User image/video behind a dark scrim with white text.
        case media
    }

    private func drawCardBackground(asset: MediaAsset?, localTime: Double) -> CardBackground {
        if let asset, let image = cardMediaImage(asset: asset, localTime: localTime) {
            drawFilled(image, in: CGRect(x: 0, y: 0, width: width, height: height), scale: 1.02, fraction: 1)
            fill(CardPalette.mediaScrim)
            drawCardAccentBar(CardPalette.ribbon)
            return .media
        }
        if let asset {
            warnCardAssetOnce(asset)
        }
        fill(CardPalette.bg)
        drawCardAccentBar(CardPalette.ribbon)
        return .cream
    }

    /// Still or moving background for a card. Videos loop when the source is
    /// shorter than the fixed card length; long sources use their first frames.
    private func cardMediaImage(asset: MediaAsset, localTime: Double) -> NSImage? {
        guard let path = asset.localPath, !path.isEmpty else { return nil }
        switch asset.kind {
        case .image:
            return ImageStore.image(path: path)
        case .video:
            guard useVideoFrames else { return ImageStore.videoThumbnail(path: path) }
            guard let source = videoSource(for: asset, start: 0) else { return nil }
            let duration = source.availableDuration
            guard duration > 0.01 else { return nil }
            return source.image(at: max(0, localTime.truncatingRemainder(dividingBy: duration)))
        }
    }

    private func drawCardAccentBar(_ color: NSColor) {
        let lineWidth = max(3, 4 * scale)
        color.setFill()
        NSBezierPath(rect: CGRect(x: margin, y: margin, width: 72 * scale, height: lineWidth)).fill()
    }

    /// One warning per asset: a card is drawn thousands of times during export.
    private func warnCardAssetOnce(_ asset: MediaAsset) {
        guard warnedCardAssets.insert(asset.id).inserted else { return }
        DebugLogger.shared.warn("Render", "card media unavailable, using brand card: \(asset.displayName)")
    }

    private func drawCard(
        kicker: String,
        headline: String,
        subline: String,
        detail: String?,
        style: CardBackground
    ) {
        let onMedia = style == .media
        let kickerColor = onMedia ? NSColor.white.withAlphaComponent(0.90) : CardPalette.ribbonText
        let headlineColor = onMedia ? CardPalette.mediaText : CardPalette.ink
        let sublineColor = onMedia ? CardPalette.gold : CardPalette.goldText
        let detailColor = onMedia ? CardPalette.mediaSubText : CardPalette.sub
        let footerColor = onMedia ? CardPalette.mediaMutedText : CardPalette.muted

        let kickerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20 * scale, weight: .heavy),
            .foregroundColor: kickerColor,
            .kern: 3 * scale
        ]
        let kickerString = NSAttributedString(string: kicker, attributes: kickerAttributes)
        kickerString.draw(at: NSPoint(x: margin, y: margin + 24 * scale))

        let headlineRect = CGRect(
            x: margin,
            y: height * (isPortrait ? 0.30 : 0.32),
            width: width - margin * 2,
            height: height * 0.26
        )
        drawFittedText(
            headline,
            in: headlineRect,
            maxFont: (isPortrait ? 78 : 62) * scale,
            minFont: 26 * scale,
            weight: .bold,
            color: headlineColor,
            alignment: .left,
            maxLines: 3,
            shadow: onMedia
        )

        if !subline.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 26 * scale, weight: .semibold),
                .foregroundColor: sublineColor
            ]
            (subline as NSString).draw(
                at: NSPoint(x: margin, y: height * (isPortrait ? 0.58 : 0.60)),
                withAttributes: attributes
            )
        }

        if let detail, !detail.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 24 * scale, weight: .medium),
                .foregroundColor: detailColor
            ]
            (detail as NSString).draw(
                at: NSPoint(x: margin, y: height * (isPortrait ? 0.64 : 0.66)),
                withAttributes: attributes
            )
        }

        let footerText = channelName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !footerText.isEmpty {
            let footer = NSAttributedString(string: footerText, attributes: [
                .font: NSFont.systemFont(ofSize: 15 * scale, weight: .semibold),
                .foregroundColor: footerColor,
                .kern: 2 * scale
            ])
            footer.draw(at: NSPoint(x: margin, y: height - margin - 20 * scale))
        }
    }

    // MARK: Media lookup

    private func product(for scene: Scene) -> Product? {
        if let id = scene.productID,
           let match = project.products.first(where: { $0.id == id }) {
            return match
        }
        return project.product
    }

    private func mediaAsset(for scene: Scene) -> MediaAsset? {
        switch scene.kind {
        case .intro:
            return project.intro
        case .outro:
            return project.outro
        default:
            let product = product(for: scene)
            if let id = scene.mediaID,
               let asset = product?.media.first(where: { $0.id == id }) {
                return asset
            }
            return product?.primaryImage
        }
    }

    private func videoSource(for asset: MediaAsset, start: Double) -> VideoSource? {
        let key = VideoKey(assetID: asset.id, start: start)
        if let existing = videoSources[key] { return existing }
        guard let path = asset.localPath,
              let source = VideoSource(path: path, start: start, ciContext: ciContext) else { return nil }
        videoSources[key] = source
        return source
    }

    private func pruneVideoSources(keep sceneIndex: Int, previous: Bool) {
        guard useVideoFrames else { return }
        var keepIDs = Set<UUID>()
        if timeline.scenes.indices.contains(sceneIndex),
           let id = mediaAsset(for: timeline.scenes[sceneIndex].scene)?.id {
            keepIDs.insert(id)
        }
        if previous, sceneIndex > 0,
           let id = mediaAsset(for: timeline.scenes[sceneIndex - 1].scene)?.id {
            keepIDs.insert(id)
        }
        for key in Array(videoSources.keys) where !keepIDs.contains(key.assetID) {
            videoSources.removeValue(forKey: key)
        }
    }

    // MARK: Primitives

    private func fill(_ color: NSColor) {
        color.setFill()
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: width, height: height)).fill()
    }

    private func drawFilled(_ image: NSImage, in rect: CGRect, scale fillScale: CGFloat, fraction: CGFloat) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let factor = max(rect.width / size.width, rect.height / size.height) * fillScale
        let drawWidth = size.width * factor
        let drawHeight = size.height * factor
        let target = CGRect(
            x: rect.midX - drawWidth / 2,
            y: rect.midY - drawHeight / 2,
            width: drawWidth,
            height: drawHeight
        )
        image.draw(
            in: target,
            from: .zero,
            operation: .sourceOver,
            fraction: fraction,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high.rawValue]
        )
    }

    private func drawFittedText(
        _ text: String,
        in rect: CGRect,
        maxFont: CGFloat,
        minFont: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment,
        maxLines: Int,
        shadow: Bool
    ) {
        let fitted = fittedFont(
            text: text,
            in: rect,
            maxFont: maxFont,
            minFont: minFont,
            weight: weight,
            alignment: alignment,
            shadow: shadow
        )
        let attributed = textAttributes(text, size: fitted.size, weight: weight, color: color, alignment: alignment, shadow: shadow)
        var options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        if !fitted.fits {
            options.insert(.truncatesLastVisibleLine)
        }
        attributed.draw(with: rect, options: options)
        _ = maxLines
    }

    private func fittedFont(
        text: String,
        in rect: CGRect,
        maxFont: CGFloat,
        minFont: CGFloat,
        weight: NSFont.Weight,
        alignment: NSTextAlignment,
        shadow: Bool
    ) -> (size: CGFloat, fits: Bool) {
        let key = [
            text,
            String(Int(rect.width.rounded())),
            String(Int(rect.height.rounded())),
            String(format: "%.1f", maxFont),
            String(format: "%.1f", minFont),
            String(format: "%.1f", weight.rawValue),
            String(alignment.rawValue),
            shadow ? "1" : "0"
        ].joined(separator: "|")
        if let cached = fittedFontCache[key] { return cached }

        var size = maxFont
        while size >= minFont {
            let attributed = textAttributes(text, size: size, weight: weight, color: .white, alignment: alignment, shadow: shadow)
            let height = attributed.boundingRect(
                with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height
            if height <= rect.height {
                let result = (size, true)
                fittedFontCache[key] = result
                return result
            }
            size -= 2 * scale
        }
        let result = (minFont, false)
        fittedFontCache[key] = result
        return result
    }

    private func textAttributes(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment,
        shadow: Bool
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        // Keep Korean words together instead of orphaning a syllable at the
        // end of a line ("... 충전 스 / 테이션").
        paragraph.lineBreakStrategy = .hangulWordPriority
        paragraph.lineSpacing = 4 * scale
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        if shadow {
            let nsShadow = NSShadow()
            nsShadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
            nsShadow.shadowBlurRadius = 6 * scale
            nsShadow.shadowOffset = NSSize(width: 0, height: 2 * scale)
            attributes[.shadow] = nsShadow
        }
        return NSAttributedString(string: text, attributes: attributes)
    }
}

// MARK: - ImageStore

enum ImageStore {
    private static let images = NSCache<NSString, NSImage>()
    private static let blurredImages = NSCache<NSString, NSImage>()
    private static let thumbnails = NSCache<NSString, NSImage>()

    static func image(path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        let key = path as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        images.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    static func blurred(_ image: NSImage, key: String, scale: CGFloat) -> NSImage? {
        let cacheKey = "\(key)-\(Int(scale * 1000))" as NSString
        if let cached = blurredImages.object(forKey: cacheKey) { return cached }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let ci = CIImage(cgImage: cg)
        let extent = ci.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let factor = (480 * scale) / max(extent.width, extent.height)
        let small = ci.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        let blurred = small
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 22 * scale])
            .cropped(to: small.extent)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let output = context.createCGImage(blurred, from: small.extent) else { return nil }
        let result = NSImage(cgImage: output, size: NSSize(width: output.width, height: output.height))
        blurredImages.setObject(result, forKey: cacheKey)
        return result
    }

    static func videoThumbnail(path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        let key = path as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        // 1s is representative of longer clips; very short clips fall back to
        // their first frame instead of returning nil.
        for seconds in [1.0, 0.0] {
            guard let cg = try? generator.copyCGImage(
                at: CMTime(seconds: seconds, preferredTimescale: 600),
                actualTime: nil
            ) else { continue }
            let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            thumbnails.setObject(image, forKey: key)
            return image
        }
        return nil
    }
}

// MARK: - VideoSource

/// Sequential frame supplier for export. Video scenes advance monotonically;
/// the last frame is cached so a transition can redraw the previous scene.
final class VideoSource {
    private let asset: AVURLAsset
    private let track: AVAssetTrack
    private let ciContext: CIContext
    private let start: Double
    private let duration: Double
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var lastImage: CGImage?
    private var lastTime: Double = -.greatestFiniteMagnitude
    private var finished = false

    init?(path: String, start: Double, ciContext: CIContext) {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let track = asset.tracks(withMediaType: .video).first else { return nil }
        let duration = asset.duration
        guard duration.seconds.isFinite, duration.seconds > start else { return nil }
        self.asset = asset
        self.track = track
        self.ciContext = ciContext
        self.start = start
        self.duration = duration.seconds
        guard restart(at: 0) else { return nil }
    }

    deinit {
        reader?.cancelReading()
    }

    /// Seconds from `start` to the end of the source. Card backgrounds use
    /// this to loop sources shorter than the fixed intro/outro length.
    var availableDuration: Double { max(0, duration - start) }

    func image(at localTime: Double) -> NSImage? {
        // Preview scrubbing jumps around; restarting is cheaper than decoding
        // every intermediate frame. Normal 30fps playback stays on the fast path.
        if localTime + 0.05 < lastTime || localTime > lastTime + 0.75 {
            restart(at: max(0, localTime))
        }
        while lastTime < localTime && !finished {
            guard let sample = output?.copyNextSampleBuffer() else {
                finished = true
                break
            }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
            guard pts.isFinite, let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let ci = CIImage(cvPixelBuffer: pixelBuffer)
            if let cg = ciContext.createCGImage(ci, from: ci.extent) {
                lastImage = cg
                lastTime = pts - start
            }
        }
        guard let cg = lastImage else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    @discardableResult
    private func restart(at localTime: Double) -> Bool {
        reader?.cancelReading()
        reader = nil
        output = nil
        lastImage = nil
        lastTime = -.greatestFiniteMagnitude
        finished = false

        let begin = start + max(0, localTime)
        guard begin < duration else {
            finished = true
            return false
        }
        guard let reader = try? AVAssetReader(asset: asset) else { return false }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: begin, preferredTimescale: 600),
            end: CMTime(seconds: duration, preferredTimescale: 600)
        )
        let settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return false }
        reader.add(output)
        guard reader.startReading() else { return false }
        self.reader = reader
        self.output = output
        return true
    }
}
