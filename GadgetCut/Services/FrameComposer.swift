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

    /// Motion of the scene being drawn. Card frames never read these, so they
    /// can stay as instance state instead of threading two more parameters
    /// through every hero/layout call.
    private var activeMotion: MotionKind = .kenBurns
    private var activeDrift: CGFloat = 1

    private struct VideoKey: Hashable {
        let assetID: UUID
        let start: Double
    }

    private var videoSources: [VideoKey: VideoSource] = [:]
    private var warnedCardAssets: Set<UUID> = []

    // Text layout is static for a given project/aspect. Export renders thousands
    // of frames, so resolve fonts and line sizes once instead of every frame.
    private struct StepKey: Hashable {
        let index: Int
        let count: Int
    }

    private struct ChipKey: Hashable {
        let keyword: String
        let portrait: Bool
    }

    private struct CaptionKey: Hashable {
        let text: String
        let wordsPerChunk: Int
    }

    private struct FittedFontKey: Hashable {
        let text: String
        let width: Int
        let height: Int
        let maxFont: Int
        let minFont: Int
        let weight: CGFloat
        let alignment: Int
        let shadow: Bool
    }

    private var brandCache: NSAttributedString?
    private var badgeCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var priceCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var counterCache: [StepKey: (text: NSAttributedString, size: CGSize)] = [:]
    private var railNumberCache: [StepKey: (text: NSAttributedString, size: CGSize)] = [:]
    private var railChipCache: [ChipKey: (text: NSAttributedString, size: CGSize)] = [:]
    private var bannerTitleCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var bannerPriceCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var calloutCache: [String: (text: NSAttributedString, size: CGSize)] = [:]
    private var fittedFontCache: [FittedFontKey: (size: CGFloat, fits: Bool)] = [:]
    private var captionPlanCache: [CaptionKey: CaptionChunker.Plan] = [:]
    private var trimmedKeywordCache: [UUID: String] = [:]
    private var sceneIndexByID: [UUID: Int] = [:]
    private let subtitleShadow = NSShadow()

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
        self.sceneIndexByID = Self.indexScenes(in: timeline)
    }

    private static func indexScenes(in timeline: Timeline) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for (index, timed) in timeline.scenes.enumerated() where result[timed.id] == nil {
            result[timed.id] = index
        }
        return result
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
            railNumberCache.removeAll()
            railChipCache.removeAll()
            fittedFontCache.removeAll()
            captionPlanCache.removeAll()
            trimmedKeywordCache.removeAll()
        }
        if timeline != self.timeline {
            sceneIndexByID = Self.indexScenes(in: timeline)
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
                space: Self.renderColorSpace,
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
        let index = sceneIndexByID[timed.id] ?? 0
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
            // Layout scenes carry their own information typography, so the
            // subtitle pass would stack a second copy of the same line.
            if drawsSubtitles, scene.layout == nil {
                drawSubtitle(scene, localTime: localTime, duration: timed.duration)
            }
            if (project.overlay ?? OverlaySettings.minimalDefault).showsCounter {
                drawCounter(index: counterIndex ?? index, count: counterCount ?? timeline.scenes.count)
            }
            drawChapterRail(
                scene: scene,
                index: counterIndex ?? index,
                count: counterCount ?? timeline.scenes.count,
                progress: progress
            )
        } else {
            drawProgress(overall: overall, card: true)
        }
        pruneVideoSources(keep: index, previous: index > 0 && localTime < transition)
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
        // Adjacent photos should not all drift the same way; derive the side
        // from the scene's position so the preview and export always match.
        activeMotion = scene.motion
        let position = sceneIndexByID[timed.id] ?? 0
        activeDrift = position.isMultiple(of: 2) ? 1 : -1
        let product = product(for: scene)
        let asset = mediaAsset(for: scene)
        let progress = max(0, min(1, localTime / max(timed.duration, 0.001)))
        // A moving clip is already the motion in the frame; keep the product
        // card still so the scene does not have two things moving at once.
        let heroProgress = scene.motion == .none ? 0 : progress
        let hero = heroImage(for: asset, scene: scene, localTime: localTime, progress: progress)
        // Full-bleed mode grows the selected image/video to cover the whole
        // canvas behind the title and caption instead of floating it as a card.
        let fillsFrame = scene.fillsFrameValue && hero != nil

        if fillsFrame, let hero {
            drawFullBleedMedia(hero, progress: heroProgress)
        } else if scene.motion != .none || asset?.kind == .image {
            if let asset, asset.kind == .image, let image = ImageStore.image(path: asset.localPath) {
                drawBackground(image, key: asset.localPath ?? "")
            } else {
                drawGradientBackground()
            }
            fill(NSColor.black.withAlphaComponent(0.55))
        } else {
            drawGradientBackground()
        }

        if let layout = scene.layout {
            drawLayoutScene(
                layout,
                scene: scene,
                product: scene.kind == .cta ? nil : product,
                hero: fillsFrame ? nil : hero,
                progress: heroProgress
            )
            return
        }

        // The closing CTA belongs to the whole roundup, not to the last item,
        // so it shows the project title instead of one product's name.
        let labelProduct = scene.kind == .cta ? nil : product
        let overlay = project.overlay ?? OverlaySettings.minimalDefault
        if overlay.style == .banner {
            // Hero first: the banner and callouts must stay legible when a
            // large imageScale pushes the product card toward the top.
            if !fillsFrame, let hero {
                drawHero(
                    hero,
                    progress: heroProgress,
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
            if !fillsFrame, let hero {
                drawHero(
                    hero,
                    progress: heroProgress,
                    imageScale: scene.imageScaleValue
                )
            }
        }
    }

    // MARK: Information layouts

    private func drawLayoutScene(
        _ layout: SceneLayout,
        scene: Scene,
        product: Product?,
        hero: NSImage?,
        progress: Double
    ) {
        drawBrandRow(product: product)
        switch layout {
        case .specCard:
            drawLayoutHero(hero, progress: progress)
            drawSpecCard(scene: scene, product: product)
        case .comparison:
            drawLayoutHero(hero, progress: progress)
            drawComparisonCard(scene: scene, product: product)
        case .statHighlight:
            if let hero {
                if isPortrait {
                    drawHero(hero, progress: progress)
                } else {
                    // Keep the stat block on the right and the product on the
                    // left so the big number never sits on the image.
                    let side = min(width * 0.44, height - 160 * scale)
                    drawHero(
                        hero,
                        progress: progress,
                        centerX: margin + side / 2,
                        top: (height - side) / 2,
                        maxSide: side
                    )
                }
            }
            drawStatHighlight(scene: scene, product: product)
        case .topHook:
            drawTopHook(scene: scene)
            if let hero { drawHero(hero, progress: progress) }
        }
    }

    /// Portrait keeps the regular centered hero and stacks the card beneath
    /// it. Landscape moves the hero to the right so the card gets a full
    /// usable column on the left.
    private func drawLayoutHero(_ hero: NSImage?, progress: Double) {
        guard let hero else { return }
        if isPortrait {
            drawHero(hero, progress: progress)
        } else {
            let side = isPortrait ? 0 : min(width * 0.38, height - 120 * scale)
            drawHero(
                hero,
                progress: progress,
                centerX: width - margin - side / 2,
                top: (height - side) / 2,
                maxSide: side
            )
        }
    }

    private func layoutRows(scene: Scene, product: Product?, limit: Int, maxLength: CGFloat) -> [String] {
        let labels = NarrationText.calloutLabels(
            features: product?.source.features ?? [],
            limit: limit,
            maxLength: Int(maxLength)
        )
        if !labels.isEmpty { return labels }
        let text = scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? [] : [text]
    }

    private func layoutCardRect(height cardHeight: CGFloat) -> CGRect {
        let cardWidth: CGFloat
        if isPortrait {
            cardWidth = width - margin * 2
        } else {
            let side = min(width * 0.38, height - 120 * scale)
            cardWidth = width - margin * 2 - side - 24 * scale
        }
        let y: CGFloat
        if isPortrait {
            // Keep the whole card above the bottom chapter rail; anchored at
            // the rail instead of the raw frame edge.
            y = max(150 * scale, height - chapterRailHeight - 20 * scale - cardHeight)
        } else {
            // Center the card against the hero column so landscape scenes do
            // not leave the lower half of the frame empty, but never let a
            // tall card slide into the rail.
            let centered = (height - cardHeight) / 2
            let maxTop = height - chapterRailHeight - 20 * scale - cardHeight
            y = max(96 * scale, min(centered, maxTop))
        }
        return CGRect(x: margin, y: y, width: cardWidth, height: cardHeight)
    }

    private func drawSpecCard(scene: Scene, product: Product?) {
        let rows = layoutRows(
            scene: scene,
            product: product,
            limit: isPortrait ? 5 : 4,
            maxLength: 34
        )
        guard !rows.isEmpty else { return }

        let rowHeight = (isPortrait ? 58 : 46) * scale
        let headerHeight = 52 * scale
        let padding = 24 * scale
        let rowGap = 12 * scale
        let cardHeight = padding * 2 + headerHeight
            + CGFloat(rows.count) * rowHeight
            + CGFloat(max(0, rows.count - 1)) * rowGap
        let card = layoutCardRect(height: cardHeight)
        drawLayoutCardBackground(card)

        let heading = L10n.string("layout.specCard.heading", language: language)
        drawLayoutHeading(
            heading,
            in: CGRect(
                x: card.minX + padding,
                y: card.minY + padding,
                width: card.width - padding * 2,
                height: headerHeight
            )
        )

        var cursorY = card.minY + padding + headerHeight
        let circleSide = 30 * scale
        for row in rows {
            let circle = CGRect(
                x: card.minX + padding,
                y: cursorY + (rowHeight - circleSide) / 2,
                width: circleSide,
                height: circleSide
            )
            accent.withAlphaComponent(0.22).setFill()
            NSBezierPath(ovalIn: circle).fill()
            drawCheckMark(in: circle, color: NSColor.white.withAlphaComponent(0.92))

            drawFittedText(
                row,
                in: CGRect(
                    x: circle.maxX + 14 * scale,
                    y: cursorY + 4 * scale,
                    width: card.width - padding * 2 - circleSide - 14 * scale,
                    height: rowHeight - 8 * scale
                ),
                maxFont: 32 * scale,
                minFont: 15 * scale,
                weight: .semibold,
                color: NSColor.white.withAlphaComponent(0.94),
                alignment: .left,
                maxLines: 1,
                shadow: false
            )
            cursorY += rowHeight + rowGap
        }
    }

    private func drawComparisonCard(scene: Scene, product: Product?) {
        let rows = layoutRows(
            scene: scene,
            product: product,
            limit: isPortrait ? 4 : 4,
            maxLength: 28
        )
        guard !rows.isEmpty else { return }

        let rowHeight = (isPortrait ? 56 : 46) * scale
        let headerHeight = 56 * scale
        let padding = 24 * scale
        let cardHeight = padding * 2 + headerHeight + CGFloat(rows.count) * rowHeight
        let card = layoutCardRect(height: cardHeight)
        drawLayoutCardBackground(card)

        let columnSplit = card.minX + card.width * 0.62
        let leftWidth = columnSplit - card.minX - padding - 16 * scale
        let rightWidth = card.maxX - padding - columnSplit

        drawFittedText(
            L10n.string("layout.comparison.feature", language: language).uppercased(),
            in: CGRect(
                x: card.minX + padding,
                y: card.minY + padding,
                width: leftWidth,
                height: headerHeight
            ),
            maxFont: 22 * scale,
            minFont: 14 * scale,
            weight: .bold,
            color: NSColor.white.withAlphaComponent(0.45),
            alignment: .left,
            maxLines: 1,
            shadow: false
        )
        drawFittedText(
            L10n.string("layout.comparison.product", language: language),
            in: CGRect(
                x: columnSplit,
                y: card.minY + padding,
                width: rightWidth,
                height: headerHeight
            ),
            maxFont: 22 * scale,
            minFont: 14 * scale,
            weight: .bold,
            color: accent.withAlphaComponent(0.95),
            alignment: .center,
            maxLines: 1,
            shadow: false
        )

        var cursorY = card.minY + padding + headerHeight
        for (index, row) in rows.enumerated() {
            if index > 0 {
                NSColor.white.withAlphaComponent(0.08).setFill()
                NSBezierPath(rect: CGRect(
                    x: card.minX + padding,
                    y: cursorY,
                    width: card.width - padding * 2,
                    height: max(1, scale)
                )).fill()
            }
            drawFittedText(
                row,
                in: CGRect(
                    x: card.minX + padding,
                    y: cursorY + 4 * scale,
                    width: leftWidth,
                    height: rowHeight - 8 * scale
                ),
                maxFont: 30 * scale,
                minFont: 15 * scale,
                weight: .medium,
                color: NSColor.white.withAlphaComponent(0.92),
                alignment: .left,
                maxLines: 1,
                shadow: false
            )

            let circleSide = 30 * scale
            let circle = CGRect(
                x: columnSplit + (rightWidth - circleSide) / 2,
                y: cursorY + (rowHeight - circleSide) / 2,
                width: circleSide,
                height: circleSide
            )
            accent.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: circle).fill()
            drawCheckMark(in: circle.insetBy(dx: 2 * scale, dy: 2 * scale), color: .white)
            cursorY += rowHeight
        }
    }

    private func drawStatHighlight(scene: Scene, product: Product?) {
        let parts = statParts(from: scene.text)
        let blockWidth = isPortrait ? width - margin * 2 : width * 0.30
        let blockX = isPortrait ? margin : width - margin - blockWidth

        let valueFont = (isPortrait ? 176 : 118) * scale
        let unitFont = (isPortrait ? 64 : 44) * scale
        let lines = NSMutableAttributedString(string: parts.value, attributes: [
            .font: NSFont.systemFont(ofSize: valueFont, weight: .heavy),
            .foregroundColor: NSColor.white
        ])
        if !parts.unit.isEmpty {
            lines.append(NSAttributedString(string: " " + parts.unit, attributes: [
                .font: NSFont.systemFont(ofSize: unitFont, weight: .bold),
                .foregroundColor: accent
            ]))
        }

        let available = blockWidth
        let measured = lines.size()
        if measured.width > available, measured.width > 0 {
            let factor = available / measured.width
            lines.addAttribute(
                .font,
                value: NSFont.systemFont(ofSize: valueFont * factor, weight: .heavy),
                range: NSRange(location: 0, length: lines.length)
            )
            if !parts.unit.isEmpty {
                let unitRange = NSRange(
                    location: max(0, lines.length - (parts.unit.count + 1)),
                    length: parts.unit.count + 1
                )
                if NSMaxRange(unitRange) <= lines.length {
                    lines.addAttribute(
                        .font,
                        value: NSFont.systemFont(ofSize: unitFont * factor, weight: .bold),
                        range: unitRange
                    )
                }
            }
        }

        let size = lines.size()
        let captionHeight = (isPortrait ? 150 : 110) * scale
        let blockHeight = 48 * scale + size.height + 12 * scale
            + 6 * scale + 22 * scale + captionHeight
        let preferredTop: CGFloat = isPortrait
            ? 1340 * scale
            : (height - 280 * scale) / 2
        let top = max(
            (isPortrait ? 110 : 90) * scale,
            min(preferredTop, chapterRailTop - 20 * scale - blockHeight)
        )

        let eyebrow = product?.source.resolvedTitle ?? project.title
        drawFittedText(
            eyebrow,
            in: CGRect(
                x: blockX,
                y: top,
                width: blockWidth,
                height: 36 * scale
            ),
            maxFont: 24 * scale,
            minFont: 13 * scale,
            weight: .semibold,
            color: NSColor.white.withAlphaComponent(0.5),
            alignment: isPortrait ? .center : .left,
            maxLines: 1,
            shadow: false
        )

        let numberY = top + 48 * scale
        let drawX = isPortrait
            ? blockX + (blockWidth - size.width) / 2
            : blockX
        lines.draw(at: NSPoint(x: drawX, y: numberY))

        let underlineY = numberY + size.height + 12 * scale
        accent.setFill()
        NSBezierPath(roundedRect: CGRect(
            x: isPortrait ? blockX + (blockWidth - 110 * scale) / 2 : blockX,
            y: underlineY,
            width: 110 * scale,
            height: 6 * scale
        ), xRadius: 3 * scale, yRadius: 3 * scale).fill()

        drawFittedText(
            scene.captionText,
            in: CGRect(
                x: blockX,
                y: underlineY + 22 * scale,
                width: blockWidth,
                height: captionHeight
            ),
            maxFont: 36 * scale,
            minFont: 18 * scale,
            weight: .medium,
            color: NSColor.white.withAlphaComponent(0.75),
            alignment: isPortrait ? .center : .left,
            maxLines: 2,
            shadow: false
        )
    }

    private func drawTopHook(scene: Scene) {
        let banner = isPortrait
            ? CGRect(
                x: margin,
                y: 96 * scale,
                width: width - margin * 2,
                height: 250 * scale
            )
            : CGRect(
                x: margin,
                y: 104 * scale,
                width: width * 0.62,
                height: 140 * scale
            )
        let path = NSBezierPath(roundedRect: banner, xRadius: 22 * scale, yRadius: 22 * scale)
        NSColor.black.withAlphaComponent(0.55).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.10).setStroke()
        path.lineWidth = max(1, scale)
        path.stroke()

        accent.setFill()
        NSBezierPath(roundedRect: CGRect(
            x: banner.minX,
            y: banner.minY,
            width: 8 * scale,
            height: banner.height
        ), xRadius: 4 * scale, yRadius: 4 * scale).fill()

        drawFittedText(
            scene.captionText,
            in: CGRect(
                x: banner.minX + 30 * scale,
                y: banner.minY + 16 * scale,
                width: banner.width - 48 * scale,
                height: banner.height - 32 * scale
            ),
            maxFont: (isPortrait ? 60 : 40) * scale,
            minFont: (isPortrait ? 28 : 20) * scale,
            weight: .heavy,
            color: NSColor.white,
            alignment: .left,
            maxLines: 2,
            shadow: false
        )
    }

    private func drawLayoutCardBackground(_ rect: CGRect) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 26 * scale, yRadius: 26 * scale)
        NSColor.black.withAlphaComponent(0.62).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.10).setStroke()
        path.lineWidth = max(1, scale)
        path.stroke()
    }

    private func drawLayoutHeading(_ text: String, in rect: CGRect) {
        accent.setFill()
        NSBezierPath(roundedRect: CGRect(
            x: rect.minX,
            y: rect.minY + 8 * scale,
            width: 5 * scale,
            height: rect.height - 16 * scale
        ), xRadius: 2.5 * scale, yRadius: 2.5 * scale).fill()
        drawFittedText(
            text,
            in: CGRect(
                x: rect.minX + 16 * scale,
                y: rect.minY,
                width: rect.width - 16 * scale,
                height: rect.height
            ),
            maxFont: 26 * scale,
            minFont: 14 * scale,
            weight: .bold,
            color: NSColor.white.withAlphaComponent(0.9),
            alignment: .left,
            maxLines: 1,
            shadow: false
        )
    }

    private func drawCheckMark(in circle: CGRect, color: NSColor) {
        let check = NSBezierPath()
        check.move(to: CGPoint(x: circle.minX + circle.width * 0.28, y: circle.midY))
        check.line(to: CGPoint(x: circle.minX + circle.width * 0.44, y: circle.midY + circle.height * 0.18))
        check.line(to: CGPoint(x: circle.minX + circle.width * 0.74, y: circle.midY - circle.height * 0.18))
        check.lineWidth = max(1.5, 2.4 * scale)
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        color.setStroke()
        check.stroke()
    }

    private static let statRegex = try? NSRegularExpression(
        pattern: #"([$₩€£]?\s?\d[\d,\.]*)\s*([A-Za-z%가-힣]{0,4})"#
    )
    private static let renderColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let gradientColorSpace = CGColorSpaceCreateDeviceRGB()
    private static let backgroundGradient = CGGradient(
        colorsSpace: gradientColorSpace,
        colors: [
            (NSColor(hexString: "#1C1C26") ?? .darkGray).cgColor,
            (NSColor(hexString: "#0B0B10") ?? .black).cgColor
        ] as CFArray,
        locations: [0, 1]
    )
    private static let scrimTopGradient = CGGradient(
        colorsSpace: gradientColorSpace,
        colors: [
            NSColor.black.withAlphaComponent(0.62).cgColor,
            NSColor.black.withAlphaComponent(0).cgColor
        ] as CFArray,
        locations: [0, 1]
    )
    private static let scrimBottomGradient = CGGradient(
        colorsSpace: gradientColorSpace,
        colors: [
            NSColor.black.withAlphaComponent(0).cgColor,
            NSColor.black.withAlphaComponent(0.86).cgColor
        ] as CFArray,
        locations: [0, 1]
    )

    /// Pulls the first number token out of the scene line. Falls back to the
    /// whole line when no digit is present so the layout never renders blank.
    private func statParts(from text: String) -> (value: String, unit: String) {
        guard let regex = Self.statRegex else {
            return (text, "")
        }
        let source = text as NSString
        guard let match = regex.firstMatch(
            in: text,
            range: NSRange(location: 0, length: source.length)
        ) else { return (text, "") }
        let value = source.substring(with: match.range(at: 1))
            .trimmingCharacters(in: .whitespaces)
        let unit = match.range(at: 2).location == NSNotFound
            ? ""
            : source.substring(with: match.range(at: 2))
        guard !value.isEmpty else { return (text, "") }
        return (value, unit)
    }

    private var isPortrait: Bool { height > width }
    private var margin: CGFloat { (isPortrait ? 60 : 96) * scale }

    /// Bottom chapter rail. Product scenes reserve this band so subtitles and
    /// information cards never sit on top of the scene number, keyword chip,
    /// or segmented progress.
    private var chapterRailHeight: CGFloat { (isPortrait ? 88 : 52) * scale }
    private var chapterRailTop: CGFloat { height - chapterRailHeight }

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

    /// Covers the full frame with the scene image/video using the same motion
    /// as the hero card, then adds top/bottom scrims so overlaid text stays
    /// readable on bright footage.
    private func drawFullBleedMedia(_ image: NSImage, progress: Double) {
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        var target = full
        let clamped = max(0, min(1, progress))
        let fillScale: CGFloat
        switch activeMotion {
        case .none:
            fillScale = 1.0
        case .punchIn:
            let t = min(1, clamped / 0.28)
            let eased = 1 - pow(1 - t, 3)
            fillScale = CGFloat(1 + 0.045 * eased)
        case .kenBurns:
            let eased = clamped * clamped * (3 - 2 * clamped)
            let zoom = 0.08 * eased
            fillScale = CGFloat(1 + zoom)
            let shift = width * CGFloat(zoom) * 0.4 * activeDrift
            target = full.offsetBy(dx: shift, dy: 0)
        }
        drawFilled(image, in: target, scale: fillScale, fraction: 1)
        drawFullBleedScrim()
    }

    private func drawFullBleedScrim() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Top scrim backs the brand row, title, price pill, and counter.
        let topHeight = (isPortrait ? 460 : 320) * scale
        if let top = Self.scrimTopGradient {
            context.drawLinearGradient(
                top,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: topHeight),
                options: []
            )
        }
        // Bottom scrim backs subtitles and blends into the chapter rail.
        let bottomStart = height * (isPortrait ? 0.58 : 0.60)
        if let bottom = Self.scrimBottomGradient {
            context.drawLinearGradient(
                bottom,
                start: CGPoint(x: 0, y: bottomStart),
                end: CGPoint(x: 0, y: height),
                options: []
            )
        }
    }

    private func drawGradientBackground() {
        if let gradient = Self.backgroundGradient {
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

    private func drawHero(
        _ image: NSImage,
        progress: Double,
        imageScale: Double = 1.0,
        centerX: CGFloat? = nil,
        top: CGFloat? = nil,
        maxSide: CGFloat? = nil
    ) {
        let baseWidth = isPortrait ? width - margin * 2 : width - margin * 2 - 200 * scale
        let baseHeight: CGFloat = (isPortrait ? 760 : 560) * scale
        let bottomLimit = chapterRailTop - 20 * scale
        // Let the user grow the product card, but never past the stage margins
        // or down onto the bottom chapter rail.
        var maxWidth = min(baseWidth * CGFloat(imageScale), width - margin * 2)
        var maxHeight = min(baseHeight * CGFloat(imageScale), bottomLimit - margin)
        if let maxSide {
            maxWidth = min(maxWidth, maxSide)
            maxHeight = min(maxHeight, maxSide)
        }
        let source = image.size
        guard source.width > 0, source.height > 0, maxWidth > 0, maxHeight > 0 else { return }
        let factor = min(maxWidth / source.width, maxHeight / source.height)
        let cardWidth = source.width * factor
        let cardHeight = source.height * factor
        let preferredTop = top ?? ((isPortrait ? 900 : 500) * scale - cardHeight / 2)
        let y = max(margin, min(preferredTop, bottomLimit - cardHeight))
        let rect = CGRect(
            x: (centerX ?? width / 2) - cardWidth / 2,
            y: y,
            width: cardWidth,
            height: cardHeight
        )
        drawHeroCard(image, in: rect, progress: progress)
    }

    private func drawHeroCard(_ image: NSImage, in rect: CGRect, progress: Double) {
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
        // Each motion kind has to look different in the frame, not just in the
        // picker: kenBurns is a slow zoom with a sideways drift, punchIn is a
        // quick push that settles, none holds still.
        let clamped = max(0, min(1, progress))
        var target = rect
        let fillScale: CGFloat
        switch activeMotion {
        case .none:
            fillScale = 1.0
        case .punchIn:
            let t = min(1, clamped / 0.28)
            let eased = 1 - pow(1 - t, 3)
            fillScale = CGFloat(1 + 0.045 * eased)
        case .kenBurns:
            let eased = clamped * clamped * (3 - 2 * clamped)
            let zoom = 0.08 * eased
            fillScale = CGFloat(1 + zoom)
            // Stay inside the zoom's overscan so no edge shows while panning.
            let shift = rect.width * CGFloat(zoom) * 0.4 * activeDrift
            target = rect.offsetBy(dx: shift, dy: 0)
        }
        drawFilled(image, in: target, scale: fillScale, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.12).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        border.lineWidth = max(1, scale)
        border.stroke()
    }

    // MARK: Subtitle / HUD

    private func captionPlan(for text: String) -> CaptionChunker.Plan {
        let wordsPerChunk = project.subtitle.wordsPerCaption
        let key = CaptionKey(text: text, wordsPerChunk: wordsPerChunk)
        if let cached = captionPlanCache[key] { return cached }
        let plan = CaptionChunker.plan(text: text, wordsPerChunk: wordsPerChunk)
        captionPlanCache[key] = plan
        return plan
    }

    private func drawSubtitle(_ scene: Scene, localTime: Double, duration: Double) {
        let style = project.subtitle.style(for: aspect)
        let progress = localTime / max(duration, 0.001)
        let plan = project.subtitle.wordByWord ? captionPlan(for: scene.captionText) : nil
        let text = plan?.caption(at: progress) ?? scene.captionText
        guard let output = SubtitleRenderer.shared.render(
            text: text,
            keyword: scene.keyword,
            style: style,
            aspect: aspect
        ) else { return }
        let entrance = subtitleEntrance(
            scene: scene,
            progress: progress,
            localTime: localTime,
            duration: duration,
            chunkStart: plan?.chunkStart(at: progress) ?? 0
        )
        guard entrance.alpha > 0.01 else { return }
        let position = project.subtitle.position(for: aspect)
        let displayWidth = output.size.width * scale
        let displayHeight = output.size.height * scale
        // Keep the caption above the chapter rail; default positions already
        // clear it, so only dragged or oversized captions move up.
        let maxBottom = chapterRailTop - 8 * scale
        let subtitleY = min(
            height * position.y - displayHeight / 2,
            maxBottom - displayHeight
        )
        let rect = CGRect(
            x: width * position.x - displayWidth / 2,
            y: subtitleY,
            width: displayWidth,
            height: displayHeight
        )
        subtitleShadow.shadowColor = NSColor.black.withAlphaComponent(style.shadowOpacity * entrance.alpha)
        subtitleShadow.shadowBlurRadius = style.shadowRadius * scale
        subtitleShadow.shadowOffset = NSSize(width: 0, height: 3 * scale)
        NSGraphicsContext.saveGraphicsState()
        subtitleShadow.set()
        // Each caption chunk rises a few pixels and settles as it fades in.
        // The transform is centred on the caption block so the text grows
        // from its own middle instead of drifting.
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let transform = NSAffineTransform()
        transform.translateX(by: center.x, yBy: center.y - entrance.rise)
        transform.scale(by: entrance.scale)
        transform.translateX(by: -center.x, yBy: -center.y)
        transform.concat()
        output.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: entrance.alpha, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Fade/rise/scale applied when a caption appears. Word-by-word captions
    /// re-animate on every chunk using the chunk's own start fraction, so the
    /// motion is identical in preview and export.
    private func subtitleEntrance(
        scene: Scene,
        progress: Double,
        localTime: Double,
        duration: Double,
        chunkStart: Double
    ) -> (alpha: CGFloat, scale: CGFloat, rise: CGFloat) {
        let start = project.subtitle.wordByWord ? chunkStart : 0
        let elapsed = localTime - start * duration
        let raw = min(max(elapsed / 0.18, 0), 1)
        // Ease-out cubic: quick attack, soft settle.
        let eased = 1 - pow(1 - raw, 3)
        let alpha = CGFloat(eased)
        let zoom = CGFloat(0.965 + 0.035 * eased)
        let rise = CGFloat((1 - eased) * 12 * scale)
        return (alpha, zoom, rise)
    }

    private func drawCounter(index: Int, count: Int) {
        let key = StepKey(index: index, count: count)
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

    /// Persistent bottom chapter rail for every product and layout scene.
    /// It carries the scene number, keyword chip, and a segment per scene so
    /// preview and export share the same structure from FrameComposer.
    private func drawChapterRail(scene: Scene, index: Int, count: Int, progress: Double) {
        let total = max(count, 1)
        let current = max(0, min(total - 1, index))
        let railRect = CGRect(x: 0, y: chapterRailTop, width: width, height: chapterRailHeight)

        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(rect: railRect).fill()
        NSColor.white.withAlphaComponent(0.10).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: chapterRailTop, width: width, height: max(1, scale))).fill()

        let horizontal = margin
        let contentWidth = width - horizontal * 2
        let numberKey = StepKey(index: current + 1, count: total)
        let number: (text: NSAttributedString, size: CGSize)
        if let cached = railNumberCache[numberKey] {
            number = cached
        } else {
            let formatted = String(format: "%02d / %02d", current + 1, total)
            let fontSize = (isPortrait ? 21 : 16) * scale
            let attributed = NSAttributedString(string: formatted, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.94),
                .kern: 0.8 * scale
            ])
            number = (attributed, attributed.size())
            railNumberCache[numberKey] = number
        }

        let rowCenterY: CGFloat
        let segmentY: CGFloat
        let segmentX: CGFloat
        let segmentWidth: CGFloat
        if isPortrait {
            rowCenterY = chapterRailTop + 29 * scale
            segmentY = chapterRailTop + 63 * scale
            segmentX = horizontal
            segmentWidth = contentWidth
        } else {
            rowCenterY = chapterRailTop + chapterRailHeight / 2
            segmentWidth = min(contentWidth * 0.34, 560 * scale)
            segmentX = width - horizontal - segmentWidth
            segmentY = rowCenterY - 3 * scale
        }

        // Accent tick + scene number.
        let tickHeight = min(18 * scale, number.size.height)
        accent.setFill()
        NSBezierPath(
            roundedRect: CGRect(
                x: horizontal,
                y: rowCenterY - tickHeight / 2,
                width: 3 * scale,
                height: tickHeight
            ),
            xRadius: 1.5 * scale,
            yRadius: 1.5 * scale
        ).fill()
        let numberX = horizontal + 11 * scale
        number.text.draw(at: NSPoint(x: numberX, y: rowCenterY - number.size.height / 2))

        // Keyword chip when the scene carries one.
        let keyword: String
        if let cached = trimmedKeywordCache[scene.id] {
            keyword = cached
        } else {
            keyword = (scene.keyword ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            trimmedKeywordCache[scene.id] = keyword
        }
        if !keyword.isEmpty {
            let chipHeight = (isPortrait ? 30 : 26) * scale
            let chipPadH = (isPortrait ? 15 : 12) * scale
            let chipGap = (isPortrait ? 14 : 12) * scale
            let chipX = numberX + number.size.width + chipGap
            let maxChipX = isPortrait ? width - horizontal : segmentX - 24 * scale
            let maxChipWidth = maxChipX - chipX
            if maxChipWidth >= 44 * scale {
                let chipKey = ChipKey(keyword: keyword, portrait: isPortrait)
                let chip: (text: NSAttributedString, size: CGSize)
                if let cached = railChipCache[chipKey] {
                    chip = cached
                } else {
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.lineBreakMode = .byTruncatingTail
                    let attributed = NSAttributedString(string: keyword, attributes: [
                        .font: NSFont.systemFont(ofSize: (isPortrait ? 15 : 13) * scale, weight: .bold),
                        .foregroundColor: NSColor.white.withAlphaComponent(0.96),
                        .kern: 0.3 * scale,
                        .paragraphStyle: paragraph
                    ])
                    chip = (attributed, attributed.size())
                    railChipCache[chipKey] = chip
                }
                let chipWidth = min(chip.size.width + chipPadH * 2, maxChipWidth)
                let chipRect = CGRect(
                    x: chipX,
                    y: rowCenterY - chipHeight / 2,
                    width: chipWidth,
                    height: chipHeight
                )
                accent.withAlphaComponent(0.92).setFill()
                NSBezierPath(
                    roundedRect: chipRect,
                    xRadius: chipHeight / 2,
                    yRadius: chipHeight / 2
                ).fill()
                let textRect = CGRect(
                    x: chipRect.minX + chipPadH,
                    y: rowCenterY - chip.size.height / 2,
                    width: max(1, chipRect.width - chipPadH * 2),
                    height: chip.size.height
                )
                chip.text.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }

        // Segmented progress: completed scenes are full, the current scene
        // fills from its local progress, upcoming scenes stay as track.
        let gap = (isPortrait ? 8 : 6) * scale
        let segmentHeight = 6 * scale
        let segmentWidthEach = max(1, (segmentWidth - gap * CGFloat(max(0, total - 1))) / CGFloat(total))
        let fillFraction = CGFloat(max(0, min(1, progress)))
        for segment in 0..<total {
            let x = segmentX + CGFloat(segment) * (segmentWidthEach + gap)
            let rect = CGRect(x: x, y: segmentY, width: segmentWidthEach, height: segmentHeight)
            let radius = segmentHeight / 2
            NSColor.white.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()

            let fraction: CGFloat
            if segment < current {
                fraction = 1
            } else if segment == current {
                fraction = fillFraction
            } else {
                fraction = 0
            }
            guard fraction > 0 else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
            accent.setFill()
            NSBezierPath(
                rect: CGRect(
                    x: rect.minX,
                    y: rect.minY,
                    width: rect.width * fraction,
                    height: rect.height
                )
            ).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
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
        let key = FittedFontKey(
            text: text,
            width: Int(rect.width.rounded()),
            height: Int(rect.height.rounded()),
            maxFont: Int((maxFont * 10).rounded()),
            minFont: Int((minFont * 10).rounded()),
            weight: weight.rawValue,
            alignment: Int(alignment.rawValue),
            shadow: shadow
        )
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
        // A failed restart used to blank the scene (black frames in the export).
        // Holding the last decoded frame is a better fallback than nothing.
        let previousImage = lastImage
        reader?.cancelReading()
        reader = nil
        output = nil
        lastImage = nil
        lastTime = -.greatestFiniteMagnitude
        finished = false

        let begin = start + max(0, localTime)
        guard begin < duration else {
            finished = true
            lastImage = previousImage
            return false
        }
        guard let reader = try? AVAssetReader(asset: asset) else {
            lastImage = previousImage
            return false
        }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: begin, preferredTimescale: 600),
            end: CMTime(seconds: duration, preferredTimescale: 600)
        )
        let settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            lastImage = previousImage
            return false
        }
        reader.add(output)
        guard reader.startReading() else {
            lastImage = previousImage
            return false
        }
        self.reader = reader
        self.output = output
        return true
    }
}
