#!/usr/bin/env swift
//
// Renders the channel intro/outro in the same style as the banner and avatar:
//   - three marketplace planes taking off from behind the gift box
//   - dark brand gradient (#241A16 -> #33261F), ribbon #E86A5F, gold #E9A13B
//
//   swift tools/brand/make-intro-outro.swift [output-directory]
//
// Output (default ~/Pictures/GadgetCut/brand):
//   intro-gift-to-me-1920x1080.mp4   3.0 s, title card with copy
//   outro-gift-to-me-1920x1080.mp4   3.5 s, subscribe CTA
//   card-intro-bg-1920x1080.mp4      2.0 s, no text (app Intro slot)
//   card-outro-bg-1920x1080.mp4      2.5 s, no text (app Outro slot)
//
// The "card" clips exist because FrameComposer paints its own kicker /
// headline / subline over media backgrounds; text would double up. Lengths
// match the 2.0 s intro and 2.5 s outro cards.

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

/// Gift box rect in the current scale (bottom-left origin).
func giftRect(w: CGFloat, h: CGFloat) -> CGRect {
    let k = h / 1080
    let size = 320 * k
    return CGRect(x: w / 2 - size / 2, y: 48 * k, width: size, height: size)
}

func planeMarks(w: CGFloat, h: CGFloat) -> [PlaneMark] {
    let k = h / 1080
    let p = makePalettes()
    return [
        PlaneMark(palette: p.amazon, mark: CGPoint(x: w / 2 - 300 * k, y: 575 * k),
                  angle: 0.62, length: 200 * k, delay: 0.45),
        PlaneMark(palette: p.ali, mark: CGPoint(x: w / 2, y: 640 * k),
                  angle: 0, length: 215 * k, delay: 0.58),
        PlaneMark(palette: p.ebay, mark: CGPoint(x: w / 2 + 300 * k, y: 575 * k),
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
    let k = h / 1080
    switch kind {
    case .intro:
        let p = easeOutCubic(seg(t, item.delay, 0.95))
        let start = CGPoint(x: w / 2 + (item.mark.x - w / 2) * 0.25, y: 200 * k)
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
    let k = h / 1080
    let cx = w / 2
    let kickerFont = latin(38 * k)
    let headlineFont = korean(112 * k)
    let subFont = korean(33 * k, heavy: false)

    switch kind {
    case .intro:
        let kickerA = easeOutCubic(seg(t, 1.25, 0.45))
        let headlineA = easeOutCubic(seg(t, 1.37, 0.45))
        let subA = easeOutCubic(seg(t, 1.50, 0.45))
        drawCenteredLine("GIFT TO ME", font: kickerFont,
                         color: goldColor.withAlphaComponent(kickerA),
                         cx: cx, y: 1008 * k + (1 - kickerA) * 16 * k, tracking: 14 * k)
        drawTwoTone("직구로 가능한 ", "지구", font: headlineFont,
                    headColor: creamColor.withAlphaComponent(headlineA),
                    tailColor: goldColor.withAlphaComponent(headlineA),
                    cx: cx, y: 862 * k + (1 - headlineA) * 18 * k, tracking: 1)
        drawCenteredLine("Amazon · AliExpress · eBay 3사 가격 비교", font: subFont,
                         color: creamColor.withAlphaComponent(0.72 * subA),
                         cx: cx, y: 796 * k + (1 - subA) * 16 * k, tracking: 0.4)
    case .outro:
        let kickerA = easeOutCubic(seg(t, 0.10, 0.35))
        let headlineA = easeOutCubic(seg(t, 1.15, 0.5))
        let subA = easeOutCubic(seg(t, 1.30, 0.5))
        drawCenteredLine("GIFT TO ME", font: kickerFont,
                         color: goldColor.withAlphaComponent(kickerA),
                         cx: cx, y: 1008 * k, tracking: 14 * k)
        drawCenteredLine("다음 상품에서 또 만나요", font: korean(100 * k),
                         color: creamColor.withAlphaComponent(headlineA),
                         cx: cx, y: 870 * k + (1 - headlineA) * 18 * k, tracking: 1)
        drawCenteredLine("구독과 알림 설정은 큰 힘이 됩니다", font: subFont,
                         color: creamColor.withAlphaComponent(0.72 * subA),
                         cx: cx, y: 796 * k + (1 - subA) * 16 * k, tracking: 0.4)
    }
}

func drawScene(_ rep: NSBitmapImageRep, width: Int, height: Int, time: Double,
               kind: ClipKind, withText: Bool) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let w = CGFloat(width)
    let h = CGFloat(height)
    let k = h / 1080
    let t = CGFloat(time)

    drawBackdrop(ctx, w: w, h: h, t: t)

    let marks = planeMarks(w: w, h: h)
    let box = giftRect(w: w, h: h)
    let trailStart = CGPoint(x: w / 2, y: 330 * k)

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
               kind: ClipKind, withText: Bool, to url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    let frameCount = Int((seconds * Double(fps)).rounded())

    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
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

    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let bytes = (attrs?[.size] as? Int) ?? 0
    print(String(format: "%@  %.2f s  %d f  %.1f MB",
                 url.lastPathComponent, seconds, frameCount,
                 Double(bytes) / 1024 / 1024))
}

// MARK: - Main

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
let base = URL(fileURLWithPath: outDir)

// Channel copies: text baked in.
try writeClip(width: 1920, height: 1080, seconds: 3.0,
              kind: .intro, withText: true,
              to: base.appendingPathComponent("intro-gift-to-me-1920x1080.mp4"))
try writeClip(width: 1920, height: 1080, seconds: 3.5,
              kind: .outro, withText: true,
              to: base.appendingPathComponent("outro-gift-to-me-1920x1080.mp4"))

// App card backgrounds: no text, lengths match FrameComposer's cards.
try writeClip(width: 1920, height: 1080, seconds: 2.0,
              kind: .intro, withText: false,
              to: base.appendingPathComponent("card-intro-bg-1920x1080.mp4"))
try writeClip(width: 1920, height: 1080, seconds: 2.5,
              kind: .outro, withText: false,
              to: base.appendingPathComponent("card-outro-bg-1920x1080.mp4"))

print("output: \(outDir)")
