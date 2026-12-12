#!/usr/bin/env swift
//
// Renders a YouTube thumbnail (1280x720) in the GadgetCut brand palette so the
// upload matches the exported video's intro/outro cards.
//
//   swift tools/brand/make-youtube-thumbnail.swift \
//     <product-image> <output.png> [line1] [line2] [line3] [price]
//
// Defaults target the Galaxy 5G SCR01 pocket router listing. Pass a square
// product crop; the one used for the current thumbnail was taken from the
// exported video at t=37.5s (scene 8) and saved as
// ~/Pictures/GadgetCut/brand/prod-scr01-543.png. NSImage also reads the WebP
// images the app stores with a .jpg extension.
//
// Palette: #241A16 -> #33261F, ribbon #E86A5F, gold #E9A13B.

import AppKit
import Foundation

let width = 1280
let height = 720
let scale = 1.0 // draw in points, output 1:1 pixels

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

// MARK: - Arguments

let args = CommandLine.arguments
let productPath = args.count > 1 ? args[1] : ""
let outputPath = args.count > 2 ? args[2] : NSString("~/Pictures/GadgetCut/brand/yt-thumb-scr01-169.png").expandingTildeInPath

let line1 = args.count > 3 ? args[3] : "SIM만 넣으면"
let line2 = args.count > 4 ? args[4] : "5G Wi-Fi"
let line3 = args.count > 5 ? args[5] : "바로 열립니다"
let price = args.count > 6 ? args[6] : "USD 85.11"

guard let product = NSImage(contentsOfFile: productPath), product.size.width > 0 else {
    FileHandle.standardError.write("cannot read product image: \(productPath)\n".data(using: .utf8)!)
    exit(1)
}

// MARK: - Drawing helpers

func korean(_ size: CGFloat, heavy: Bool = true) -> NSFont {
    let name = heavy ? "AppleSDGothicNeo-Heavy" : "AppleSDGothicNeo-Bold"
    return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: heavy ? .heavy : .bold)
}

func latin(_ size: CGFloat, weight: NSFont.Weight = .bold) -> NSFont {
    NSFont(name: "HelveticaNeue-Bold", size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}

@discardableResult
func drawText(_ text: String,
              font: NSFont,
              color: NSColor,
              at point: CGPoint,
              tracking: CGFloat = 0,
              shadow: NSShadow? = nil) -> CGSize {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
    ]
    let string = NSAttributedString(string: text, attributes: attrs)
    let size = string.size()
    let previous = NSGraphicsContext.current
    if let shadow {
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        string.draw(at: point)
        NSGraphicsContext.restoreGraphicsState()
        _ = previous
    } else {
        string.draw(at: point)
    }
    return size
}

func aspectFill(_ image: NSImage, in rect: CGRect, source: CGRect? = nil) {
    let sourceRect = source ?? CGRect(origin: .zero, size: image.size)
    let scale = max(rect.width / sourceRect.width, rect.height / sourceRect.height)
    let drawSize = CGSize(width: sourceRect.width * scale, height: sourceRect.height * scale)
    let drawRect = CGRect(x: rect.midX - drawSize.width / 2,
                          y: rect.midY - drawSize.height / 2,
                          width: drawSize.width,
                          height: drawSize.height)
    image.draw(in: drawRect, from: sourceRect, operation: .sourceOver, fraction: 1)
}

func roundedRectShadow(_ rect: CGRect, radius: CGFloat) {
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
    shadow.shadowBlurRadius = 44
    shadow.shadowOffset = CGSize(width: 0, height: -20)
    shadow.set()
    NSColor.black.setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

// MARK: - Render

let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                           pixelsWide: width,
                           pixelsHigh: height,
                           bitsPerSample: 8,
                           samplesPerPixel: 4,
                           hasAlpha: true,
                           isPlanar: false,
                           colorSpaceName: .deviceRGB,
                           bytesPerRow: 0,
                           bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let ctx = NSGraphicsContext.current!.cgContext
let w = CGFloat(width)
let h = CGFloat(height)

// Base diagonal gradient.
let baseGradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [darkStart.cgColor, darkEnd.cgColor] as CFArray,
                              locations: [0, 1])!
ctx.drawLinearGradient(baseGradient,
                       start: CGPoint(x: 0, y: h),
                       end: CGPoint(x: w, y: 0),
                       options: [])

// Two soft ribbon bands, same geometry family as the brand backgrounds.
func drawRibbon(center: CGPoint, angle: CGFloat, length: CGFloat, halfWidth: CGFloat, alpha: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle)
    let band = CGRect(x: -length / 2, y: -halfWidth * 2, width: length, height: halfWidth * 4)
    let colors = [
        ribbonColor.withAlphaComponent(0).cgColor,
        ribbonColor.withAlphaComponent(alpha).cgColor,
        ribbonColor.withAlphaComponent(alpha).cgColor,
        ribbonColor.withAlphaComponent(0).cgColor,
    ]
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: colors as CFArray,
                              locations: [0, 0.42, 0.58, 1])!
    ctx.addRect(band)
    ctx.clip()
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: 0, y: -halfWidth * 2),
                           end: CGPoint(x: 0, y: halfWidth * 2),
                           options: [])
    ctx.restoreGState()
}

let ribbonAngle: CGFloat = -0.347 // matches the stills' 0.94 / -0.34 direction
drawRibbon(center: CGPoint(x: w * 0.80, y: h * 0.16), angle: ribbonAngle,
           length: h * 0.62, halfWidth: h * 0.048, alpha: 0.13)
drawRibbon(center: CGPoint(x: w * 0.18, y: h * 0.92), angle: ribbonAngle,
           length: h * 0.46, halfWidth: h * 0.042, alpha: 0.09)

// Warm glow behind the product card.
let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                      colors: [goldColor.withAlphaComponent(0.13).cgColor,
                               goldColor.withAlphaComponent(0).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow,
                       startCenter: CGPoint(x: w * 0.80, y: h * 0.52), startRadius: 0,
                       endCenter: CGPoint(x: w * 0.80, y: h * 0.52), endRadius: h * 0.52,
                       options: [])

// MARK: Product card

let card = CGRect(x: 706, y: 96, width: 536, height: 536)
roundedRectShadow(card, radius: 34)

ctx.saveGState()
NSBezierPath(roundedRect: card, xRadius: 34, yRadius: 34).addClip()
NSColor.white.setFill()
card.fill()
aspectFill(product, in: card)
ctx.restoreGState()

NSColor.white.withAlphaComponent(0.14).setStroke()
let cardBorder = NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: 34, yRadius: 34)
cardBorder.lineWidth = 1
cardBorder.stroke()

// MARK: Copy

// Brand mark.
ribbonColor.setFill()
NSBezierPath(rect: CGRect(x: 76, y: 648, width: 46, height: 6)).fill()
drawText("GIFT TO ME", font: latin(25), color: NSColor.white.withAlphaComponent(0.92),
         at: CGPoint(x: 76, y: 606), tracking: 4.5)

// Headline.
let kicker = "휴대용 5G 포켓 라우터"
drawText(kicker, font: korean(27, heavy: false), color: goldColor,
         at: CGPoint(x: 76, y: 540), tracking: 1.5)

let textShadow = NSShadow()
textShadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
textShadow.shadowBlurRadius = 16
textShadow.shadowOffset = CGSize(width: 0, height: -4)

drawText(line1, font: korean(64), color: NSColor.white, at: CGPoint(x: 72, y: 448), shadow: textShadow)
drawText(line2, font: korean(124), color: NSColor.white, at: CGPoint(x: 68, y: 300), shadow: textShadow)
drawText(line3, font: korean(48), color: goldColor, at: CGPoint(x: 76, y: 222), shadow: textShadow)

// Price pill.
let priceFont = NSFont(name: "Menlo-Bold", size: 31) ?? NSFont.monospacedDigitSystemFont(ofSize: 31, weight: .bold)
let priceString = NSAttributedString(string: price, attributes: [
    .font: priceFont,
    .foregroundColor: goldColor,
    .kern: 0.5,
])
let priceSize = priceString.size()
let pill = CGRect(x: 76, y: 118, width: priceSize.width + 44, height: 58)
goldColor.withAlphaComponent(0.10).setFill()
NSBezierPath(roundedRect: pill, xRadius: 29, yRadius: 29).fill()
goldColor.withAlphaComponent(0.85).setStroke()
let pillBorder = NSBezierPath(roundedRect: pill.insetBy(dx: 0.75, dy: 0.75), xRadius: 28, yRadius: 28)
pillBorder.lineWidth = 1.5
pillBorder.stroke()
priceString.draw(at: CGPoint(x: pill.minX + 22, y: pill.minY + (pill.height - priceSize.height) / 2))

// Marketplace + model, small, bottom-left of the copy column.
drawText("ALIEXPRESS · 잠금 해제 · SCR01", font: korean(20, heavy: false),
         color: NSColor.white.withAlphaComponent(0.55),
         at: CGPoint(x: 78, y: 74), tracking: 0.5)

NSGraphicsContext.restoreGraphicsState()

// MARK: - Save

guard let data = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("png encode failed\n".data(using: .utf8)!)
    exit(1)
}
let outputURL = URL(fileURLWithPath: outputPath)
try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)
do {
    try data.write(to: outputURL)
} catch {
    FileHandle.standardError.write("write failed: \(error)\n".data(using: .utf8)!)
    exit(1)
}
print(outputURL.path)
