#!/usr/bin/env swift
//
// Renders YouTube channel art for "Gift to Me | 직구로 가능한 Jikgu":
//   - banner  2560x1440 (YouTube downscales; safe area 1544x423 centered)
//   - avatar   800x800  (shown as a 98px circle)
//
//   swift tools/brand/make-channel-art.swift [output-directory]
//
// Palette follows the app brand: #241A16 -> #33261F, ribbon #E86A5F, gold #E9A13B.

import AppKit
import Foundation

let args = CommandLine.arguments
let outDir = args.count > 1
    ? NSString(string: args[1]).expandingTildeInPath
    : NSString(string: "~/Pictures/GadgetCut/brand").expandingTildeInPath

func srgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let ribbonColor = srgb(0xE86A5F)
let goldColor = srgb(0xE9A13B)
let darkStart = srgb(0x241A16)
let darkEnd = srgb(0x33261F)
let creamStart = srgb(0xFCF4E9)
let creamEnd = srgb(0xF0DDC5)
let ink = srgb(0x241A16)
let creamInk = srgb(0x3A2B24)

func korean(_ size: CGFloat, heavy: Bool = true) -> NSFont {
    let name = heavy ? "AppleSDGothicNeo-Heavy" : "AppleSDGothicNeo-Bold"
    return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: heavy ? .heavy : .bold)
}

func latin(_ size: CGFloat, weight: NSFont.Weight = .bold) -> NSFont {
    NSFont(name: "HelveticaNeue-Bold", size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}

func textWidth(_ text: String, font: NSFont, tracking: CGFloat = 0) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: font, .kern: tracking]).size().width
}

func textHeight(_ text: String, font: NSFont) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: font]).size().height
}

@discardableResult
func drawText(_ text: String, font: NSFont, color: NSColor,
              x: CGFloat, y: CGFloat, tracking: CGFloat = 0,
              shadow: NSShadow? = nil) -> CGSize {
    let string = NSAttributedString(string: text, attributes: [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
    ])
    let size = string.size()
    if let shadow {
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        string.draw(at: CGPoint(x: x, y: y))
        NSGraphicsContext.restoreGraphicsState()
    } else {
        string.draw(at: CGPoint(x: x, y: y))
    }
    return size
}

func drawCentered(_ text: String, font: NSFont, color: NSColor,
                  cx: CGFloat, cy: CGFloat, tracking: CGFloat = 0,
                  shadow: NSShadow? = nil) {
    let w = textWidth(text, font: font, tracking: tracking)
    let h = textHeight(text, font: font)
    drawText(text, font: font, color: color, x: cx - w / 2, y: cy - h / 2,
             tracking: tracking, shadow: shadow)
}

/// Draws two same-font runs side by side, centered as one line.
func drawTwoTone(_ head: String, _ tail: String, font: NSFont,
                 headColor: NSColor, tailColor: NSColor,
                 cx: CGFloat, cy: CGFloat, tracking: CGFloat = 0,
                 shadow: NSShadow? = nil) {
    let headW = textWidth(head, font: font, tracking: tracking)
    let tailW = textWidth(tail, font: font, tracking: tracking)
    let h = textHeight(head, font: font)
    let x = cx - (headW + tailW) / 2
    drawText(head, font: font, color: headColor, x: x, y: cy - h / 2,
             tracking: tracking, shadow: shadow)
    drawText(tail, font: font, color: tailColor, x: x + headW, y: cy - h / 2,
             tracking: tracking, shadow: shadow)
}

func linearGradient(_ colors: [NSColor], _ locations: [CGFloat],
                    from: CGPoint, to: CGPoint) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
               colors: colors.map(\.cgColor) as CFArray,
               locations: locations)!
}

func drawRibbonBand(_ ctx: CGContext, center: CGPoint, angle: CGFloat,
                    length: CGFloat, halfWidth: CGFloat, alpha: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle)
    let band = CGRect(x: -length / 2, y: -halfWidth * 2, width: length, height: halfWidth * 4)
    let colors = [
        ribbonColor.withAlphaComponent(0),
        ribbonColor.withAlphaComponent(alpha),
        ribbonColor.withAlphaComponent(alpha),
        ribbonColor.withAlphaComponent(0),
    ]
    let gradient = linearGradient(colors, [0, 0.42, 0.58, 1],
                                  from: CGPoint(x: 0, y: -halfWidth * 2),
                                  to: CGPoint(x: 0, y: halfWidth * 2))
    ctx.addRect(band)
    ctx.clip()
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: 0, y: -halfWidth * 2),
                           end: CGPoint(x: 0, y: halfWidth * 2),
                           options: [])
    ctx.restoreGState()
}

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
    // Lid reads one step lighter than the body.
    (body.blended(withFraction: 0.12, of: .white) ?? body).setFill()
    NSBezierPath(roundedRect: lidRect, xRadius: w * 0.05, yRadius: w * 0.05).fill()

    // Vertical ribbon over body + lid. Clip to the box silhouette so the
    // ribbon follows the rounded corners instead of poking out square.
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

    // Bow, seated on the lid so it reads as attached rather than floating.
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

func save(_ rep: NSBitmapImageRep, _ name: String) {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write("png encode failed: \(name)\n".data(using: .utf8)!)
        return
    }
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                             withIntermediateDirectories: true)
    do {
        try data.write(to: url)
        print("\(url.path)  \(data.count / 1024)KB")
    } catch {
        FileHandle.standardError.write("write failed: \(error)\n".data(using: .utf8)!)
    }
}

// MARK: - Banner

let bannerW = 2560
let bannerH = 1440
// YouTube guarantees this region on every device (1235x338 at 2048x1152).
let safe = CGRect(x: 508, y: 508, width: 1544, height: 424)

func renderBanner(dark: Bool) -> NSBitmapImageRep {
    let rep = makeRep(bannerW, bannerH)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let w = CGFloat(bannerW), h = CGFloat(bannerH)

    let background: [NSColor] = dark
        ? [darkStart, darkEnd]
        : [creamStart, creamEnd]
    let base = linearGradient(background, [0, 1],
                              from: CGPoint(x: 0, y: h), to: CGPoint(x: w, y: 0))
    ctx.drawLinearGradient(base, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])

    // Ribbon bands echo the app's intro/outro cards.
    drawRibbonBand(ctx, center: CGPoint(x: w * 0.12, y: h * 0.86), angle: -0.347,
                   length: h * 0.95, halfWidth: h * 0.030, alpha: dark ? 0.16 : 0.11)
    drawRibbonBand(ctx, center: CGPoint(x: w * 0.90, y: h * 0.20), angle: -0.347,
                   length: h * 0.85, halfWidth: h * 0.026, alpha: dark ? 0.12 : 0.09)

    // Warm glow under the copy.
    let glowCenter = CGPoint(x: w * 0.5, y: h * 0.48)
    let glow = linearGradient(
        [goldColor.withAlphaComponent(dark ? 0.14 : 0.20), goldColor.withAlphaComponent(0)],
        [0, 1], from: glowCenter, to: glowCenter)
    ctx.drawRadialGradient(glow,
                           startCenter: glowCenter, startRadius: 0,
                           endCenter: glowCenter, endRadius: h * 0.46,
                           options: [])

    // Gift glyphs live outside the safe area, so they only show on TV/desktop.
    let decorColor = dark ? NSColor.white.withAlphaComponent(0.055)
                          : ribbonColor.withAlphaComponent(0.13)
    let ribbonDeco = dark ? ribbonColor.withAlphaComponent(0.10)
                          : goldColor.withAlphaComponent(0.35)

    func decorGift(center: CGPoint, size: CGFloat, angle: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        drawGift(ctx,
                 rect: CGRect(x: -size / 2, y: -size / 2, width: size, height: size),
                 body: decorColor, ribbon: ribbonDeco)
        ctx.restoreGState()
    }

    decorGift(center: CGPoint(x: 236, y: 470), size: 250, angle: -0.13)
    decorGift(center: CGPoint(x: 2320, y: 500), size: 290, angle: 0.10)
    decorGift(center: CGPoint(x: 2140, y: 1090), size: 150, angle: -0.06)
    decorGift(center: CGPoint(x: 420, y: 1080), size: 130, angle: 0.08)

    // Copy, all inside the safe area.
    let primary = dark ? NSColor.white : ink
    let accent = dark ? goldColor : srgb(0xC98A2E)
    let secondary = dark ? NSColor.white.withAlphaComponent(0.72) : creamInk.withAlphaComponent(0.78)

    let kickerFont = latin(34)
    let mainFont = korean(150)
    let subFont = korean(41, heavy: false)

    // Brand bar + kicker.
    ribbonColor.setFill()
    let barW: CGFloat = 64
    NSBezierPath(rect: CGRect(x: safe.midX - barW / 2, y: 878, width: barW, height: 7)).fill()
    drawCentered("GIFT TO ME", font: kickerFont, color: secondary,
                 cx: safe.midX, cy: 838, tracking: 12)

    // Headline.
    let shadow = NSShadow()
    shadow.shadowColor = (dark ? NSColor.black : srgb(0x8A6A4A)).withAlphaComponent(0.32)
    shadow.shadowBlurRadius = 26
    shadow.shadowOffset = CGSize(width: 0, height: -8)
    drawTwoTone("직구로 가능한 ", "지구", font: mainFont,
                headColor: primary, tailColor: accent,
                cx: safe.midX, cy: 700, tracking: 2, shadow: shadow)

    // Sub line.
    drawCentered("Amazon · AliExpress · eBay 3사 가격 비교",
                 font: subFont, color: secondary,
                 cx: safe.midX, cy: 566, tracking: 0.6)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// MARK: - Avatar

let avatarSize = 800

struct PlanePalette {
    let body: NSColor
    let leftWing: NSColor
    let rightWing: NSColor
    let tail: NSColor
}

/// Top-view airliner pieces, nose toward +y, ~188 units nose-to-tail.
/// Kept as separate paths so wings/tail can carry their own brand color.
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

    // One union silhouette casts the shadow, so part edges stay seam-free.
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

    // Cockpit glass suggests the direction of flight.
    NSColor.white.withAlphaComponent(0.92).setFill()
    for dx in [-7.0, 0.0, 7.0] {
        NSBezierPath(ovalIn: CGRect(x: dx - 2.6, y: 68, width: 5.2, height: 7.6)).fill()
    }

    ctx.restoreGState()
}

/// Dashed takeoff trail, drawn before the box so it starts from behind the gift.
func strokeTrail(_ ctx: CGContext,
                 from: CGPoint, c1: CGPoint, c2: CGPoint, to: CGPoint) {
    ctx.saveGState()
    ctx.setStrokeColor(NSColor(srgbRed: 1, green: 0.94, blue: 0.86, alpha: 0.55).cgColor)
    ctx.setLineWidth(4.5)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [11, 11])
    let path = CGMutablePath()
    path.move(to: from)
    path.addCurve(to: to, control1: c1, control2: c2)
    ctx.addPath(path)
    ctx.strokePath()
    ctx.restoreGState()
}

func renderAvatar() -> NSBitmapImageRep {
    let rep = makeRep(avatarSize, avatarSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(avatarSize)
    let center = CGPoint(x: s / 2, y: s / 2)
    let disc = NSBezierPath(ovalIn: CGRect(x: 0, y: 0, width: s, height: s))

    // Warm disc; corners stay transparent so YouTube's circle mask is clean.
    ctx.saveGState()
    disc.addClip()
    let bg = linearGradient([srgb(0xEF8168), srgb(0xC0492F)],
                            [0, 1],
                            from: CGPoint(x: 0, y: s),
                            to: CGPoint(x: s, y: 0))
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    // Bottom vignette keeps the disc from looking flat.
    let vignette = linearGradient([srgb(0x7E2A1C, 0), srgb(0x7E2A1C, 0.35)],
                                  [0, 1],
                                  from: CGPoint(x: center.x, y: s * 0.55),
                                  to: CGPoint(x: center.x, y: 0))
    ctx.drawLinearGradient(vignette,
                           start: CGPoint(x: center.x, y: s * 0.55),
                           end: CGPoint(x: center.x, y: 0),
                           options: [])
    ctx.restoreGState()

    // Everything above the disc sits inside the circle.
    ctx.saveGState()
    disc.addClip()

    // Takeoff trails fan out from behind the gift.
    strokeTrail(ctx, from: CGPoint(x: 400, y: 300),
                c1: CGPoint(x: 388, y: 400), c2: CGPoint(x: 320, y: 480),
                to: CGPoint(x: 232, y: 556))
    strokeTrail(ctx, from: CGPoint(x: 400, y: 300),
                c1: CGPoint(x: 400, y: 410), c2: CGPoint(x: 400, y: 510),
                to: CGPoint(x: 400, y: 612))
    strokeTrail(ctx, from: CGPoint(x: 400, y: 300),
                c1: CGPoint(x: 412, y: 400), c2: CGPoint(x: 480, y: 480),
                to: CGPoint(x: 568, y: 556))

    // Amazon (orange), AliExpress (red), eBay (blue with 4-color wings).
    let amazon = PlanePalette(body: srgb(0xFF9900), leftWing: srgb(0xF08A00),
                              rightWing: srgb(0xF08A00), tail: srgb(0xF08A00))
    let aliExpress = PlanePalette(body: srgb(0xE62E04), leftWing: srgb(0xD32900),
                                  rightWing: srgb(0xD32900), tail: srgb(0xD32900))
    let ebay = PlanePalette(body: srgb(0x0064D2), leftWing: srgb(0xE53238),
                            rightWing: srgb(0xF5AF02), tail: srgb(0x86B817))

    drawPlane(ctx, center: CGPoint(x: 190, y: 615), angle: 0.62, length: 170, palette: amazon)
    drawPlane(ctx, center: CGPoint(x: 400, y: 700), angle: 0, length: 170, palette: aliExpress)
    drawPlane(ctx, center: CGPoint(x: 610, y: 615), angle: -0.62, length: 170, palette: ebay)

    // Gift box: white body, gold ribbon.
    let boxSize = s * 0.40
    let boxRect = CGRect(x: center.x - boxSize / 2, y: 105,
                         width: boxSize, height: boxSize)
    let boxShadow = NSShadow()
    boxShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    boxShadow.shadowBlurRadius = 46
    boxShadow.shadowOffset = CGSize(width: 0, height: -16)
    NSGraphicsContext.saveGraphicsState()
    boxShadow.set()
    drawGift(ctx, rect: boxRect, body: NSColor.white, ribbon: goldColor)
    NSGraphicsContext.restoreGraphicsState()

    ctx.restoreGState()

    // Hairline gold rim.
    goldColor.withAlphaComponent(0.55).setStroke()
    let rim = NSBezierPath(ovalIn: CGRect(x: 6, y: 6, width: s - 12, height: s - 12))
    rim.lineWidth = 5
    rim.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// MARK: - Run

print("safe area: \(Int(safe.width))x\(Int(safe.height)) @ \(Int(safe.minX)),\(Int(safe.minY))")

let headlineWidth = textWidth("직구로 가능한 지구", font: korean(150), tracking: 2)
let subWidth = textWidth("Amazon · AliExpress · eBay 3사 가격 비교", font: korean(41, heavy: false), tracking: 0.6)
print("headline width: \(Int(headlineWidth)) / safe \(Int(safe.width))")
print("sub width: \(Int(subWidth)) / safe \(Int(safe.width))")

save(renderBanner(dark: true), "yt-banner-gift-to-me-2560x1440-dark.png")
save(renderBanner(dark: false), "yt-banner-gift-to-me-2560x1440-cream.png")
save(renderAvatar(), "yt-avatar-gift-to-me-800x800.png")
