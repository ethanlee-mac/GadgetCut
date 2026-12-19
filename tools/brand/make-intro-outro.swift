#!/usr/bin/env swift
//
// Renders the channel intro/outro in the same style as the banner and avatar:
//   - three marketplace planes taking off from behind the gift box
//   - dark brand gradient (#241A16 -> #33261F), ribbon #E86A5F, gold #E9A13B
//
//   swift tools/brand/make-intro-outro.swift [output-directory]
//
// Output (default ~/Pictures/GadgetCut/brand):
//   intro-gift-to-me-1920x1080.mp4   3.0 s, title card with copy + stinger
//   outro-gift-to-me-1920x1080.mp4   3.5 s, subscribe CTA + stinger
//   intro-gift-to-me-1080x1920.mp4   3.0 s, Shorts/mobile cut
//   outro-gift-to-me-1080x1920.mp4   3.5 s, Shorts/mobile cut
//   card-intro-bg-*.mp4 / card-outro-bg-*.mp4  no text, no audio (app slots)
//
// The "card" clips exist because FrameComposer paints its own kicker /
// headline / subline over media backgrounds; text would double up. Lengths
// match the 2.0 s intro and 2.5 s outro cards. They stay silent because the
// app mixes its own BGM over the cards.

import AVFoundation
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outDir = args.count > 1
    ? NSString(string: args[1]).expandingTildeInPath
    : NSString(string: "~/Pictures/GadgetCut/brand").expandingTildeInPath

let fps = 30

func srgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let ribbonColor = srgb(0xE86A5F)
let goldColor = srgb(0xE9A13B)
let creamColor = srgb(0xFCF4E9)
let inkColor = srgb(0x241A16)
let darkStart = srgb(0x241A16)
let darkEnd = srgb(0x33261F)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: - Easing

func clamp01(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
func easeOutCubic(_ v: CGFloat) -> CGFloat {
    let x = clamp01(v)
    return CGFloat(1 - pow(Double(1 - x), 3))
}
func easeInCubic(_ v: CGFloat) -> CGFloat {
    let x = clamp01(v)
    return CGFloat(pow(Double(x), 3))
}
func easeOutBack(_ v: CGFloat) -> CGFloat {
    let x = clamp01(v)
    let c1: CGFloat = 1.70158
    let c3 = c1 + 1
    let d = Double(x - 1)
    return CGFloat(1 + c3 * d * d * d + c1 * d * d)
}
/// Normalized 0...1 progress for the window [start, start + dur].
func seg(_ t: CGFloat, _ start: CGFloat, _ dur: CGFloat) -> CGFloat {
    dur <= 0 ? (t >= start ? 1 : 0) : clamp01((t - start) / dur)
}

// MARK: - Text

func korean(_ size: CGFloat, heavy: Bool = true) -> NSFont {
    let name = heavy ? "AppleSDGothicNeo-Heavy" : "AppleSDGothicNeo-Bold"
    return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: heavy ? .heavy : .bold)
}

func latin(_ size: CGFloat) -> NSFont {
    NSFont(name: "HelveticaNeue-Bold", size: size) ?? NSFont.systemFont(ofSize: size, weight: .bold)
}

func textWidth(_ text: String, font: NSFont, tracking: CGFloat = 0) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: font, .kern: tracking]).size().width
}

func textHeight(_ text: String, font: NSFont) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: font]).size().height
}

/// Shrinks a font until the line fits `maxWidth`. Portrait uses this so the
/// long subline never clips on a 1080-wide frame.
func fitted(_ text: String, font: NSFont, maxWidth: CGFloat,
            tracking: CGFloat = 0) -> NSFont {
    let width = textWidth(text, font: font, tracking: tracking)
    guard width > maxWidth, width > 0 else { return font }
    let size = font.pointSize * maxWidth / width
    return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
}

func drawText(_ text: String, font: NSFont, color: NSColor,
              x: CGFloat, y: CGFloat, tracking: CGFloat = 0) {
    let string = NSAttributedString(string: text, attributes: [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
    ])
    string.draw(at: CGPoint(x: x, y: y))
}

/// Draws one line centered on `cx`, bottom-left origin, bottom at `y`.
func drawCenteredLine(_ text: String, font: NSFont, color: NSColor,
                      cx: CGFloat, y: CGFloat, tracking: CGFloat = 0) {
    let w = textWidth(text, font: font, tracking: tracking)
    drawText(text, font: font, color: color, x: cx - w / 2, y: y, tracking: tracking)
}

/// Two same-font runs side by side, centered as one line.
func drawTwoTone(_ head: String, _ tail: String, font: NSFont,
                 headColor: NSColor, tailColor: NSColor,
                 cx: CGFloat, y: CGFloat, tracking: CGFloat = 0) {
    let headW = textWidth(head, font: font, tracking: tracking)
    let tailW = textWidth(tail, font: font, tracking: tracking)
    let x = cx - (headW + tailW) / 2
    drawText(head, font: font, color: headColor, x: x, y: y, tracking: tracking)
    drawText(tail, font: font, color: tailColor, x: x + headW, y: y, tracking: tracking)
}

// MARK: - Bitmap / gradients

func makeRep(_ width: Int, _ height: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    return rep
}

func gradient(_ colors: [NSColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: sRGB,
               colors: colors.map(\.cgColor) as CFArray,
               locations: locations)!
}

// MARK: - Gift box (same construction as the avatar)

/// Front-view gift box: body, lid, vertical ribbon, bow.
/// `rect` is the full bounding box including the bow.
func drawGift(_ ctx: CGContext, rect: CGRect, body: NSColor, ribbon: NSColor) {
    let w = rect.width
    let h = rect.height
    let bowH = h * 0.24
    let lidH = h * 0.17
    let bodyH = h - bowH - lidH
    let bodyRect = CGRect(x: rect.minX, y: rect.minY, width: w, height: bodyH)
    let lidRect = CGRect(x: rect.minX - w * 0.035,
                         y: rect.maxY - bowH - lidH,
                         width: w * 1.07,
                         height: lidH)

    body.setFill()
    NSBezierPath(roundedRect: bodyRect, xRadius: w * 0.06, yRadius: w * 0.06).fill()
    (body.blended(withFraction: 0.12, of: .white) ?? body).setFill()
    NSBezierPath(roundedRect: lidRect, xRadius: w * 0.05, yRadius: w * 0.05).fill()

    // Ribbon over body + lid, clipped to the silhouette.
    ribbon.setFill()
    let ribbonRect = CGRect(x: rect.midX - w * 0.075,
                            y: bodyRect.minY,
                            width: w * 0.15,
                            height: bodyH + lidH)
    let silhouette = NSBezierPath()
    silhouette.append(NSBezierPath(roundedRect: bodyRect, xRadius: w * 0.06, yRadius: w * 0.06))
    silhouette.append(NSBezierPath(roundedRect: lidRect, xRadius: w * 0.05, yRadius: w * 0.05))
    NSGraphicsContext.saveGraphicsState()
    silhouette.addClip()
    NSBezierPath(rect: ribbonRect).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Bow seated on the lid.
    let bowCenter = CGPoint(x: rect.midX, y: lidRect.maxY - bowH * 0.02)
    ctx.saveGState()
    ctx.translateBy(x: bowCenter.x, y: bowCenter.y)
    ctx.setFillColor(ribbon.cgColor)
    for sign in [-1.0, 1.0] {
        ctx.saveGState()
        ctx.rotate(by: CGFloat(sign) * 0.52)
        ctx.translateBy(x: CGFloat(sign) * w * 0.105, y: 0)
        ctx.fillEllipse(in: CGRect(x: -w * 0.10, y: -bowH * 0.24,
                                   width: w * 0.20, height: bowH * 0.48))
        ctx.restoreGState()
    }
    ctx.fillEllipse(in: CGRect(x: -w * 0.045, y: -w * 0.045,
                               width: w * 0.09, height: w * 0.09))
    ctx.restoreGState()
}

// MARK: - Planes (same shapes as the avatar)

struct PlanePalette {
    let body: NSColor
    let leftWing: NSColor
    let rightWing: NSColor
    let tail: NSColor
}

/// Top-view airliner, nose toward +y, ~188 units nose-to-tail.
func planeParts() -> (body: NSBezierPath, leftWing: NSBezierPath, rightWing: NSBezierPath,
                      leftTail: NSBezierPath, rightTail: NSBezierPath) {
    let body = NSBezierPath()
    body.move(to: CGPoint(x: 0, y: 95))
    body.curve(to: CGPoint(x: 17, y: 52),
               controlPoint1: CGPoint(x: 9, y: 82), controlPoint2: CGPoint(x: 16, y: 66))
    body.line(to: CGPoint(x: 19, y: -84))
    body.curve(to: CGPoint(x: 0, y: -93),
               controlPoint1: CGPoint(x: 19, y: -90), controlPoint2: CGPoint(x: 11, y: -93))
    body.curve(to: CGPoint(x: -19, y: -84),
               controlPoint1: CGPoint(x: -11, y: -93), controlPoint2: CGPoint(x: -19, y: -90))
    body.line(to: CGPoint(x: -17, y: 52))
    body.curve(to: CGPoint(x: 0, y: 95),
               controlPoint1: CGPoint(x: -16, y: 66), controlPoint2: CGPoint(x: -9, y: 82))
    body.close()

    let leftWing = NSBezierPath()
    leftWing.move(to: CGPoint(x: -19, y: 26))
    leftWing.line(to: CGPoint(x: -76, y: -22))
    leftWing.line(to: CGPoint(x: -78, y: -34))
    leftWing.line(to: CGPoint(x: -21, y: -36))
    leftWing.close()

    let rightWing = NSBezierPath()
    rightWing.move(to: CGPoint(x: 19, y: 26))
    rightWing.line(to: CGPoint(x: 76, y: -22))
    rightWing.line(to: CGPoint(x: 78, y: -34))
    rightWing.line(to: CGPoint(x: 21, y: -36))
    rightWing.close()

    let leftTail = NSBezierPath()
    leftTail.move(to: CGPoint(x: -19, y: -58))
    leftTail.line(to: CGPoint(x: -56, y: -78))
    leftTail.line(to: CGPoint(x: -57, y: -86))
    leftTail.line(to: CGPoint(x: -19, y: -80))
    leftTail.close()

    let rightTail = NSBezierPath()
    rightTail.move(to: CGPoint(x: 19, y: -58))
    rightTail.line(to: CGPoint(x: 56, y: -78))
    rightTail.line(to: CGPoint(x: 57, y: -86))
    rightTail.line(to: CGPoint(x: 19, y: -80))
    rightTail.close()

    return (body, leftWing, rightWing, leftTail, rightTail)
}

func drawPlane(_ ctx: CGContext, center: CGPoint, angle: CGFloat, length: CGFloat,
               palette: PlanePalette) {
    let parts = planeParts()
    let scale = length / 188

    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle)
    ctx.scaleBy(x: scale, y: scale)

    let union = NSBezierPath()
    union.append(parts.body)
    union.append(parts.leftWing)
    union.append(parts.rightWing)
    union.append(parts.leftTail)
    union.append(parts.rightTail)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -9), blur: 26,
                  color: NSColor.black.withAlphaComponent(0.30).cgColor)
    NSColor.black.setFill()
    union.fill()
    ctx.restoreGState()

    palette.leftWing.setFill()
    parts.leftWing.fill()
    palette.rightWing.setFill()
    parts.rightWing.fill()
    palette.tail.setFill()
    parts.leftTail.fill()
    parts.rightTail.fill()
    palette.body.setFill()
    parts.body.fill()

    NSColor.white.withAlphaComponent(0.92).setFill()
    for dx in [-7.0, 0.0, 7.0] {
        NSBezierPath(ovalIn: CGRect(x: dx - 2.6, y: 68, width: 5.2, height: 7.6)).fill()
    }
    ctx.restoreGState()
}

/// Dashed takeoff trail from behind the gift to the plane's tail.
func strokeTrail(_ ctx: CGContext, from: CGPoint, to: CGPoint, bulge: CGFloat,
                 alpha: CGFloat, dashPhase: CGFloat) {
    guard alpha > 0.01 else { return }
    let control = CGPoint(x: from.x + (to.x - from.x) * 0.45,
                          y: from.y + (to.y - from.y) * 0.72 + bulge)
    ctx.saveGState()
    ctx.setStrokeColor(NSColor(srgbRed: 1, green: 0.94, blue: 0.86,
                               alpha: 0.55 * alpha).cgColor)
    ctx.setLineWidth(4.5)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: dashPhase, lengths: [11, 11])
    let path = CGMutablePath()
    path.move(to: from)
    path.addQuadCurve(to: to, control: control)
    ctx.addPath(path)
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - Backdrop

func drawBackdrop(_ ctx: CGContext, w: CGFloat, h: CGFloat, t: CGFloat) {
    let base = gradient([darkStart, darkEnd], [0, 1])
    ctx.drawLinearGradient(base, start: .zero, end: CGPoint(x: w, y: h), options: [])

    // Ribbons drift on a 4 s cycle, matching the still backgrounds' corners.
    let shortest = min(w, h)
    let phase = 2 * CGFloat.pi * t / 4
    let angle = atan2(0.34, 0.94)
    let halfWidth = shortest * 0.045
    let length = shortest * 0.62
    let items: [(center: CGPoint, phase: CGFloat)] = [
        (CGPoint(x: 0.82 * w, y: 0.86 * h), 0),
        (CGPoint(x: 0.18 * w, y: 0.14 * h), .pi),
    ]
    for item in items {
        let drift = sin(phase + item.phase) * shortest * 0.012
        ctx.saveGState()
        ctx.translateBy(x: item.center.x + drift * 0.34,
                        y: item.center.y + drift * 0.94)
        ctx.rotate(by: angle)
        let alpha = 0.10 + 0.03 * sin(phase + item.phase)
        let band = CGRect(x: -length / 2, y: -halfWidth * 2,
                          width: length, height: halfWidth * 4)
        let colors = [
            ribbonColor.withAlphaComponent(0),
            ribbonColor.withAlphaComponent(alpha),
            ribbonColor.withAlphaComponent(alpha),
            ribbonColor.withAlphaComponent(0),
        ]
        let g = gradient(colors, [0, 0.42, 0.58, 1])
        ctx.addRect(band)
        ctx.clip()
        ctx.drawLinearGradient(g,
                               start: CGPoint(x: 0, y: -halfWidth * 2),
                               end: CGPoint(x: 0, y: halfWidth * 2),
                               options: [])
        ctx.restoreGState()
    }

    // Warm glow rising from the gift position.
    let glowCenter = CGPoint(x: 0.5 * w, y: 0.30 * h)
    let radius = shortest * 0.55 * (1 + 0.04 * sin(phase))
    let glowAlpha = 0.10 + 0.02 * sin(phase)
    let glow = gradient([goldColor.withAlphaComponent(glowAlpha),
                         goldColor.withAlphaComponent(0)], [0, 1])
    ctx.drawRadialGradient(glow, startCenter: glowCenter, startRadius: 0,
                           endCenter: glowCenter, endRadius: radius, options: [])
}

// MARK: - Scene

enum ClipKind { case intro, outro }

struct PlaneMark {
    let palette: PlanePalette
    let mark: CGPoint
    let angle: CGFloat
    let length: CGFloat
    let delay: CGFloat
    /// Trail target: just behind the tail (plane tail sits at -0.49 * length).
    var tail: CGPoint {
        CGPoint(x: mark.x - cos(angle) * length * 0.56,
                y: mark.y - sin(angle) * length * 0.56)
    }
}

func makePalettes() -> (amazon: PlanePalette, ali: PlanePalette, ebay: PlanePalette) {
    let amazon = PlanePalette(body: srgb(0xFF9900), leftWing: srgb(0xF08A00),
                              rightWing: srgb(0xF08A00), tail: srgb(0xF08A00))
    let ali = PlanePalette(body: srgb(0xE62E04), leftWing: srgb(0xD32900),
                           rightWing: srgb(0xD32900), tail: srgb(0xD32900))
    let ebay = PlanePalette(body: srgb(0x0064D2), leftWing: srgb(0xE53238),
                            rightWing: srgb(0xF5AF02), tail: srgb(0x86B817))
    return (amazon, ali, ebay)
}

/// Portrait clips scale from width so the three planes still fit; landscape
/// clips keep the original height-based scale.
func isPortrait(_ w: CGFloat, _ h: CGFloat) -> Bool { h > w }

func designScale(w: CGFloat, h: CGFloat) -> CGFloat {
    isPortrait(w, h) ? w / 1080 : h / 1080
}

/// Gift box rect in the current scale (bottom-left origin).
/// Portrait sits a little higher so the take-off arc has room above it.
func giftRect(w: CGFloat, h: CGFloat) -> CGRect {
    let k = designScale(w: w, h: h)
    let size = 320 * k
    let bottom = isPortrait(w, h) ? h * 0.165 : 48 * k
    return CGRect(x: w / 2 - size / 2, y: bottom, width: size, height: size)
}

func planeMarks(w: CGFloat, h: CGFloat) -> [PlaneMark] {
    let k = designScale(w: w, h: h)
    let p = makePalettes()
    let sideY = isPortrait(w, h) ? h * 0.50 : 575 * k
    return [
        PlaneMark(palette: p.amazon, mark: CGPoint(x: w / 2 - 300 * k, y: sideY),
                  angle: 0.62, length: 200 * k, delay: 0.45),
        PlaneMark(palette: p.ali, mark: CGPoint(x: w / 2, y: sideY + 65 * k),
                  angle: 0, length: 215 * k, delay: 0.58),
        PlaneMark(palette: p.ebay, mark: CGPoint(x: w / 2 + 300 * k, y: sideY),
                  angle: -0.62, length: 200 * k, delay: 0.71),
    ]
}

func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

/// Plane transform at time t. Intro: launch from behind the gift to the mark.
/// Outro: hold the mark, then climb off the top of the frame.
func planeState(_ item: PlaneMark, kind: ClipKind, t: CGFloat, w: CGFloat, h: CGFloat)
    -> (center: CGPoint, angle: CGFloat, progress: CGFloat) {
    let k = designScale(w: w, h: h)
    let box = giftRect(w: w, h: h)
    switch kind {
    case .intro:
        let p = easeOutCubic(seg(t, item.delay, 0.95))
        let start = CGPoint(x: w / 2 + (item.mark.x - w / 2) * 0.25,
                            y: box.minY + 150 * k)
        let center = lerp(start, item.mark, p)
        return (center, item.angle * p, p)
    case .outro:
        let p = easeInCubic(seg(t, 0.55, 1.05))
        let outward = (item.mark.x - w / 2)
        let center = CGPoint(x: item.mark.x + (outward * 0.6) * p,
                             y: item.mark.y + 820 * k * p)
        let tilt: CGFloat = item.angle >= 0 ? 0.45 : -0.45
        return (center, item.angle + tilt * p, 1 - p)
    }
}

func drawCopy(w: CGFloat, h: CGFloat, t: CGFloat, kind: ClipKind) {
    let k = designScale(w: w, h: h)
    let portrait = isPortrait(w, h)
    let cx = w / 2
    let kickerFont = latin((portrait ? 34 : 38) * k)
    let headlineFont = korean((portrait ? 104 : 112) * k)
    let subFont = korean((portrait ? 30 : 33) * k, heavy: false)

    // Portrait stacks copy in the upper band and leaves the lower half to the
    // gift and the take-off arc; landscape keeps the wide banner arrangement.
    let kickerY = portrait ? h * 0.838 : 1008 * k
    let headlineY = portrait ? h * 0.752 : 862 * k
    let subY = portrait ? h * 0.696 : 796 * k

    switch kind {
    case .intro:
        let kickerA = easeOutCubic(seg(t, 1.25, 0.45))
        let headlineA = easeOutCubic(seg(t, 1.37, 0.45))
        let subA = easeOutCubic(seg(t, 1.50, 0.45))
        let headlineF = fitted("직구로 가능한 지구", font: headlineFont,
                               maxWidth: w * 0.88, tracking: 1)
        let subF = fitted("Amazon · AliExpress · eBay 3사 가격 비교",
                          font: subFont, maxWidth: w * 0.88, tracking: 0.4)
        drawCenteredLine("GIFT TO ME", font: kickerFont,
                         color: goldColor.withAlphaComponent(kickerA),
                         cx: cx, y: kickerY + (1 - kickerA) * 16 * k, tracking: 14 * k)
        drawTwoTone("직구로 가능한 ", "지구", font: headlineF,
                    headColor: creamColor.withAlphaComponent(headlineA),
                    tailColor: goldColor.withAlphaComponent(headlineA),
                    cx: cx, y: headlineY + (1 - headlineA) * 18 * k, tracking: 1)
        drawCenteredLine("Amazon · AliExpress · eBay 3사 가격 비교", font: subF,
                         color: creamColor.withAlphaComponent(0.72 * subA),
                         cx: cx, y: subY + (1 - subA) * 16 * k, tracking: 0.4)
    case .outro:
        let kickerA = easeOutCubic(seg(t, 0.10, 0.35))
        let headlineA = easeOutCubic(seg(t, 1.15, 0.5))
        let subA = easeOutCubic(seg(t, 1.30, 0.5))
        let headlineF = fitted("다음 상품에서 또 만나요",
                               font: korean((portrait ? 80 : 100) * k),
                               maxWidth: w * 0.88, tracking: 1)
        let subF = fitted("구독과 알림 설정은 큰 힘이 됩니다",
                          font: subFont, maxWidth: w * 0.88, tracking: 0.4)
        drawCenteredLine("GIFT TO ME", font: kickerFont,
                         color: goldColor.withAlphaComponent(kickerA),
                         cx: cx, y: kickerY, tracking: 14 * k)
        drawCenteredLine("다음 상품에서 또 만나요", font: headlineF,
                         color: creamColor.withAlphaComponent(headlineA),
                         cx: cx, y: (portrait ? h * 0.760 : 870 * k) + (1 - headlineA) * 18 * k,
                         tracking: 1)
        drawCenteredLine("구독과 알림 설정은 큰 힘이 됩니다", font: subF,
                         color: creamColor.withAlphaComponent(0.72 * subA),
                         cx: cx, y: subY + (1 - subA) * 16 * k, tracking: 0.4)
    }
}

func drawScene(_ rep: NSBitmapImageRep, width: Int, height: Int, time: Double,
               kind: ClipKind, withText: Bool) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let w = CGFloat(width)
    let h = CGFloat(height)
    let k = designScale(w: w, h: h)
    let t = CGFloat(time)

    drawBackdrop(ctx, w: w, h: h, t: t)

    let marks = planeMarks(w: w, h: h)
    let box = giftRect(w: w, h: h)
    let trailStart = CGPoint(x: w / 2, y: box.minY + 290 * k)

    // Trails first: their start hides behind the box, which is drawn last.
    // The endpoint follows the plane so the dashes read as contrails stretching
    // out of the box rather than fixed strings left behind.
    for item in marks {
        let state = planeState(item, kind: kind, t: t, w: w, h: h)
        let tail = CGPoint(x: state.center.x - cos(state.angle) * item.length * 0.56,
                           y: state.center.y - sin(state.angle) * item.length * 0.56)
        strokeTrail(ctx, from: trailStart, to: tail, bulge: 26 * k,
                    alpha: state.progress, dashPhase: -t * 60)
    }

    for item in marks {
        // Intro: keep each plane hidden inside the box until its launch, so the
        // translucent gift pop does not reveal ghost planes.
        if kind == .intro, t < item.delay { continue }
        let state = planeState(item, kind: kind, t: t, w: w, h: h)
        drawPlane(ctx, center: state.center, angle: state.angle,
                  length: item.length, palette: item.palette)
    }

    // Gift: pops in during the intro, then only breathes.
    var giftRectNow = box
    var giftAlpha: CGFloat = 1
    if kind == .intro {
        let gp = seg(t, 0.10, 0.70)
        let scale = 0.6 + 0.4 * easeOutBack(gp)
        giftAlpha = clamp01(gp * 2.2)
        ctx.saveGState()
        ctx.translateBy(x: box.midX, y: box.midY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -box.midX, y: -box.midY)
    }
    let bob = sin(2 * CGFloat.pi * (t - 0.9) / 1.8) * 6 * k
    giftRectNow.origin.y += bob

    // Gold ring pulse in the outro, radiating from the box.
    if kind == .outro {
        let rp = seg(t, 1.05, 0.95)
        if rp > 0 && rp < 1 {
            let radius = (120 + 300 * easeOutCubic(rp)) * k
            ctx.saveGState()
            ctx.setStrokeColor(goldColor.withAlphaComponent(0.45 * (1 - rp)).cgColor)
            ctx.setLineWidth(6 * k)
            ctx.strokeEllipse(in: CGRect(x: box.midX - radius, y: box.midY - radius * 0.55,
                                         width: radius * 2, height: radius * 1.1))
            ctx.restoreGState()
        }
    }

    ctx.saveGState()
    ctx.setAlpha(giftAlpha)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
    shadow.shadowBlurRadius = 46 * k
    shadow.shadowOffset = CGSize(width: 0, height: -16 * k)
    shadow.set()
    drawGift(ctx, rect: giftRectNow, body: NSColor.white, ribbon: goldColor)
    ctx.restoreGState()

    if kind == .intro {
        ctx.restoreGState() // gift pop transform
    }

    if withText {
        drawCopy(w: w, h: h, t: t, kind: kind)
    }

    // Short fade from near-black so the first frame is not a hard cut.
    // Card backgrounds skip it: the app may loop them, and a 0.3 s dip at the
    // loop point would read as a flicker.
    let fade = withText ? 1 - easeOutCubic(seg(t, 0, 0.30)) : 0
    if fade > 0.001 {
        ctx.setFillColor(NSColor(srgbRed: 0x14 / 255, green: 0x0E / 255,
                                 blue: 0x0B / 255, alpha: fade).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    }

    NSGraphicsContext.restoreGraphicsState()
}

// MARK: - Stinger audio

/// Deterministic white noise so re-renders produce the same file.
struct RNG {
    private var state: UInt64 = 0x9E37_79B9_7F4A_7C15
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state & 0xFFFFFF) / Double(0xFFFFFF) * 2 - 1
    }
}

/// State-variable band-pass for the take-off whooshes.
final class NoiseBand {
    private var low = 0.0
    private var band = 0.0
    private var rng = RNG()

    func sample(cutoff: Double, q: Double, sampleRate: Double) -> Double {
        let f = 2 * sin(Double.pi * min(cutoff, sampleRate * 0.45) / sampleRate)
        low += f * band
        let high = rng.next() - low - q * band
        band += f * high
        return band
    }
}

struct AudioTrack {
    let sampleRate: Double
    private(set) var left: [Float]
    private(set) var right: [Float]

    init(seconds: Double, sampleRate: Double = 44_100) {
        self.sampleRate = sampleRate
        let n = max(1, Int((seconds * sampleRate).rounded()))
        left = [Float](repeating: 0, count: n)
        right = [Float](repeating: 0, count: n)
    }

    /// Mixes one voice with constant-power pan (-1 left ... 1 right).
    mutating func add(start: Double, duration: Double, gain: Double, pan: Double,
                      voice: (Double) -> Double) {
        let s0 = Int((start * sampleRate).rounded())
        let n = Int((duration * sampleRate).rounded())
        let gl = cos((pan + 1) * .pi / 4) * gain
        let gr = sin((pan + 1) * .pi / 4) * gain
        for i in 0..<n {
            let idx = s0 + i
            guard idx >= 0, idx < left.count else { continue }
            let v = Float(voice(Double(i) / sampleRate))
            left[idx] += v * Float(gl)
            right[idx] += v * Float(gr)
        }
    }

    /// Normalizes the peak to -1 dBFS, then fades the very start/end.
    mutating func finish(fadeIn: Double = 0.02, fadeOut: Double = 0.25) {
        var peak: Float = 0
        for i in 0..<left.count {
            peak = max(peak, abs(left[i]), abs(right[i]))
        }
        let target: Float = 0.89
        let scale: Float = peak > 0 ? min(target / peak, 8) : 1
        let fadeInN = Int(fadeIn * sampleRate)
        let fadeOutN = Int(fadeOut * sampleRate)
        for i in 0..<left.count {
            var g: Float = scale
            if i < fadeInN { g *= Float(i) / Float(max(fadeInN, 1)) }
            let remain = left.count - i
            if remain < fadeOutN { g *= Float(remain) / Float(max(fadeOutN, 1)) }
            left[i] *= g
            right[i] *= g
        }
    }
}

func padEnvelope(_ t: Double, _ dur: Double,
                 attack: Double = 0.55, release: Double = 0.55) -> Double {
    let a = min(max(t / attack, 0), 1)
    let r = min(max((dur - t) / release, 0), 1)
    let shaped = a * a * (3 - 2 * a)
    return shaped * r
}

func padChord(_ freqs: [Double], t: Double, dur: Double) -> Double {
    guard padEnvelope(t, dur) > 0 else { return 0 }
    var sum = 0.0
    for (i, f) in freqs.enumerated() {
        let detune = i % 2 == 0 ? 1.0 : 1.0018
        let weight = i == 0 ? 1.0 : 0.62
        sum += sin(2 * .pi * f * detune * t) * weight
    }
    let tremolo = 1 + 0.06 * sin(2 * .pi * 0.35 * t)
    return sum / Double(freqs.count) * padEnvelope(t, dur) * tremolo
}

func bellVoice(_ t: Double, base: Double, decay: Double = 4.0) -> Double {
    let attack = min(t / 0.006, 1)
    let env = exp(-t * decay) * attack
    let body = sin(2 * .pi * base * t)
    let second = 0.36 * sin(2 * .pi * base * 2.01 * t) * exp(-t * decay * 1.6)
    let third = 0.14 * sin(2 * .pi * base * 3.02 * t) * exp(-t * decay * 2.6)
    return (body + second + third) * env
}

/// Warm D-major pad, three take-off whooshes and a gift chime. Original
/// synthesis only: no samples, so the file stays license-clean.
func makeStinger(seconds: Double, kind: ClipKind) -> AudioTrack {
    let rate = 44_100.0
    var track = AudioTrack(seconds: seconds, sampleRate: rate)
    let chord = [146.83, 220.00, 293.66, 369.99] // D3 A3 D4 F#4

    track.add(start: 0, duration: seconds, gain: 0.085, pan: 0) { t in
        padChord(chord, t: t, dur: seconds)
    }
    track.add(start: 0.05, duration: seconds - 0.05, gain: 0.05, pan: -0.25) { t in
        let sub = sin(2 * .pi * 73.42 * t)
        return sub * padEnvelope(t, seconds - 0.05, attack: 0.7, release: 0.6)
    }

    // Planes: left, center, right. Each launch gets a swept noise burst.
    let launches: [(start: Double, pan: Double, top: Double)] = kind == .intro
        ? [(0.45, -0.62, 5.2), (0.58, 0, 5.8), (0.71, 0.62, 5.2)]
        : [(0.55, -0.62, 4.4), (0.68, 0, 5.0), (0.81, 0.62, 4.4)]
    for launch in launches {
        let duration = 0.85
        let noise = NoiseBand()
        track.add(start: launch.start, duration: duration, gain: 0.14,
                  pan: launch.pan) { t in
            let p = min(t / duration, 1)
            let cutoff = 360 * pow(launch.top, p)
            let env = pow(sin(.pi * p), 1.15)
            return noise.sample(cutoff: cutoff, q: 0.72, sampleRate: rate) * env
        }
    }

    switch kind {
    case .intro:
        // Gift pops at 0.10-0.70, chime lands with it.
        track.add(start: 0.62, duration: 1.5, gain: 0.11, pan: 0) { t in
            bellVoice(t, base: 739.99, decay: 3.4)
        }
        track.add(start: 0.64, duration: 1.5, gain: 0.07, pan: 0.18) { t in
            bellVoice(t, base: 1_174.66, decay: 4.6)
        }
        // Copy reveal: a quiet high sparkle.
        track.add(start: 1.28, duration: 0.9, gain: 0.045, pan: -0.1) { t in
            bellVoice(t, base: 1_480.0, decay: 7.0)
        }
    case .outro:
        // CTA lift: A4 -> D5, plus the ring pulse under it.
        track.add(start: 1.15, duration: 1.9, gain: 0.10, pan: -0.15) { t in
            bellVoice(t, base: 440.0, decay: 2.6)
        }
        track.add(start: 1.36, duration: 1.8, gain: 0.095, pan: 0.15) { t in
            bellVoice(t, base: 587.33, decay: 2.8)
        }
        let ring = NoiseBand()
        track.add(start: 1.02, duration: 0.9, gain: 0.06, pan: 0) { t in
            let p = min(t / 0.9, 1)
            let env = pow(1 - p, 2)
            return ring.sample(cutoff: 900 + 1_800 * p, q: 1.1, sampleRate: rate) * env
        }
    }

    track.finish(fadeOut: kind == .intro ? 0.3 : 0.4)
    return track
}

func writeStinger(seconds: Double, kind: ClipKind, to url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    let track = makeStinger(seconds: seconds, kind: kind)
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: track.sampleRate,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: 128_000,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    guard let format = AVAudioFormat(standardFormatWithSampleRate: track.sampleRate,
                                     channels: 2),
          let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                        frameCapacity: AVAudioFrameCount(track.left.count))
    else {
        throw NSError(domain: "IntroOutro", code: 20,
                      userInfo: [NSLocalizedDescriptionKey: "audio buffer alloc failed"])
    }
    buffer.frameLength = AVAudioFrameCount(track.left.count)
    if let channels = buffer.floatChannelData {
        for i in 0..<track.left.count {
            channels[0][i] = track.left[i]
            channels[1][i] = track.right[i]
        }
    }
    try file.write(from: buffer)
}

/// Copies the video track and adds the stinger without re-encoding video.
func mux(video: URL, audio: URL, to url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    let composition = AVMutableComposition()
    let videoAsset = AVURLAsset(url: video)
    let audioAsset = AVURLAsset(url: audio)
    guard let sourceVideo = videoAsset.tracks(withMediaType: .video).first,
          let sourceAudio = audioAsset.tracks(withMediaType: .audio).first,
          let videoTrack = composition.addMutableTrack(
              withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
          let audioTrack = composition.addMutableTrack(
              withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else {
        throw NSError(domain: "IntroOutro", code: 21,
                      userInfo: [NSLocalizedDescriptionKey: "mux track lookup failed"])
    }
    let duration = videoAsset.duration
    try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                   of: sourceVideo, at: .zero)
    try audioTrack.insertTimeRange(
        CMTimeRange(start: .zero, duration: CMTimeMinimum(audioAsset.duration, duration)),
        of: sourceAudio, at: .zero)

    guard let export = AVAssetExportSession(asset: composition,
                                            presetName: AVAssetExportPresetPassthrough)
    else {
        throw NSError(domain: "IntroOutro", code: 22,
                      userInfo: [NSLocalizedDescriptionKey: "export session unavailable"])
    }
    export.outputURL = url
    export.outputFileType = .mp4
    export.shouldOptimizeForNetworkUse = true
    let done = DispatchSemaphore(value: 0)
    export.exportAsynchronously { done.signal() }
    done.wait()
    guard export.status == .completed else {
        throw export.error ?? NSError(domain: "IntroOutro", code: 23)
    }
}

// MARK: - Encoding

func pixelContext(width: Int, height: Int, data: UnsafeMutableRawPointer,
                  bytesPerRow: Int) -> CGContext? {
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue
        | CGBitmapInfo.byteOrder32Little.rawValue
    return CGContext(data: data, width: width, height: height,
                     bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                     space: sRGB, bitmapInfo: info)
}

func writeClip(width: Int, height: Int, seconds: Double,
               kind: ClipKind, withText: Bool, audio: Bool, to url: URL) throws {
    // Audio clips are written silent first, then muxed so the H.264 stream is
    // copied untouched instead of re-encoded.
    let silentURL: URL
    if audio {
        silentURL = url.deletingLastPathComponent().appendingPathComponent(
            ".\(url.deletingPathExtension().lastPathComponent)-silent.mp4")
    } else {
        silentURL = url
    }
    try? FileManager.default.removeItem(at: silentURL)
    try? FileManager.default.removeItem(at: url)
    let frameCount = Int((seconds * Double(fps)).rounded())

    let writer = try AVAssetWriter(outputURL: silentURL, fileType: .mp4)
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 10_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: fps,
            AVVideoExpectedSourceFrameRateKey: fps,
        ],
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
        ]
    )
    writer.add(input)

    guard writer.startWriting() else {
        throw writer.error ?? NSError(domain: "IntroOutro", code: 1)
    }
    writer.startSession(atSourceTime: .zero)
    guard let pool = adaptor.pixelBufferPool else {
        throw NSError(domain: "IntroOutro", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "pixel buffer pool missing"])
    }

    let rep = makeRep(width, height)
    for frame in 0..<frameCount {
        while !input.isReadyForMoreMediaData {
            usleep(2_000)
        }
        drawScene(rep, width: width, height: height,
                  time: Double(frame) / Double(fps),
                  kind: kind, withText: withText)
        guard let image = rep.cgImage else {
            throw NSError(domain: "IntroOutro", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "bitmap to CGImage failed"])
        }

        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else {
            throw NSError(domain: "IntroOutro", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "pixel buffer alloc failed"])
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        guard let data = CVPixelBufferGetBaseAddress(buffer),
              let ctx = pixelContext(width: width, height: height, data: data,
                                     bytesPerRow: CVPixelBufferGetBytesPerRow(buffer)) else {
            CVPixelBufferUnlockBaseAddress(buffer, [])
            throw NSError(domain: "IntroOutro", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "context failed"])
        }
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? NSError(domain: "IntroOutro", code: 6,
                                          userInfo: [NSLocalizedDescriptionKey: "append failed"])
        }
    }

    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else {
        throw writer.error ?? NSError(domain: "IntroOutro", code: 7)
    }

    if audio {
        let audioURL = url.deletingLastPathComponent().appendingPathComponent(
            ".\(url.deletingPathExtension().lastPathComponent)-stinger.m4a")
        do {
            try writeStinger(seconds: seconds, kind: kind, to: audioURL)
            try mux(video: silentURL, audio: audioURL, to: url)
        } catch {
            try? FileManager.default.removeItem(at: silentURL)
            try? FileManager.default.removeItem(at: audioURL)
            throw error
        }
        try? FileManager.default.removeItem(at: silentURL)
        try? FileManager.default.removeItem(at: audioURL)
    }

    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let bytes = (attrs?[.size] as? Int) ?? 0
    print(String(format: "%@  %.2f s  %d f  %.1f MB",
                 url.lastPathComponent, seconds, frameCount,
                 Double(bytes) / 1024 / 1024))
}

// MARK: - Main

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
let base = URL(fileURLWithPath: outDir)

// Channel copies: text baked in + brand stinger.
try writeClip(width: 1920, height: 1080, seconds: 3.0,
              kind: .intro, withText: true, audio: true,
              to: base.appendingPathComponent("intro-gift-to-me-1920x1080.mp4"))
try writeClip(width: 1920, height: 1080, seconds: 3.5,
              kind: .outro, withText: true, audio: true,
              to: base.appendingPathComponent("outro-gift-to-me-1920x1080.mp4"))
try writeClip(width: 1080, height: 1920, seconds: 3.0,
              kind: .intro, withText: true, audio: true,
              to: base.appendingPathComponent("intro-gift-to-me-1080x1920.mp4"))
try writeClip(width: 1080, height: 1920, seconds: 3.5,
              kind: .outro, withText: true, audio: true,
              to: base.appendingPathComponent("outro-gift-to-me-1080x1920.mp4"))

// App card backgrounds: no text, no audio, lengths match FrameComposer's cards.
try writeClip(width: 1920, height: 1080, seconds: 2.0,
              kind: .intro, withText: false, audio: false,
              to: base.appendingPathComponent("card-intro-bg-1920x1080.mp4"))
try writeClip(width: 1920, height: 1080, seconds: 2.5,
              kind: .outro, withText: false, audio: false,
              to: base.appendingPathComponent("card-outro-bg-1920x1080.mp4"))
try writeClip(width: 1080, height: 1920, seconds: 2.0,
              kind: .intro, withText: false, audio: false,
              to: base.appendingPathComponent("card-intro-bg-1080x1920.mp4"))
try writeClip(width: 1080, height: 1920, seconds: 2.5,
              kind: .outro, withText: false, audio: false,
              to: base.appendingPathComponent("card-outro-bg-1080x1920.mp4"))

print("output: \(outDir)")
