#!/usr/bin/env swift
//
// Generates the optional dark brand backgrounds used by the intro/outro
// picker. The app never bundles these files; they are written outside the
// repository so the user can choose them in Finish > Intro / Outro.
//
//   swift tools/brand/make-brand-backgrounds.swift
//
// Output:
//   ~/Pictures/GadgetCut/brand/brand-bg-1920x1080.png
//   ~/Pictures/GadgetCut/brand/brand-bg-1080x1920.png
//
// Palette: #241A16 -> #33261F diagonal, ribbon #E86A5F at 10%, gold #E9A13B
// at 6%. No text or logo: FrameComposer draws the card copy on top. Ribbons
// stay in the corners so the central safe area stays clear in both crops.

import AppKit
import Foundation

let ribbon = (r: 0xE8, g: 0x6A, b: 0x5F)
let gold = (r: 0xE9, g: 0xA1, b: 0x3B)
let darkStart = (r: 0x24, g: 0x1A, b: 0x16)
let darkEnd = (r: 0x33, g: 0x26, b: 0x1F)

func blend(_ base: (r: Double, g: Double, b: Double),
           _ color: (r: Double, g: Double, b: Double),
           alpha: Double) -> (r: Double, g: Double, b: Double) {
    (
        base.r * (1 - alpha) + color.r * alpha,
        base.g * (1 - alpha) + color.g * alpha,
        base.b * (1 - alpha) + color.b * alpha
    )
}

func render(width: Int, height: Int) -> [UInt8] {
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
    let w = Double(width)
    let h = Double(height)
    let shortest = min(w, h)

    // Two short diagonal ribbons hugging opposite corners. Limiting each
    // segment keeps the central safe area clear for the card copy.
    let ribbons: [(center: (x: Double, y: Double), halfLength: Double, alpha: Double)] = [
        ((0.80, 0.10), shortest * 0.28, 0.10),
        ((0.20, 0.90), shortest * 0.28, 0.10),
    ]
    let direction = (x: 0.94, y: -0.34)
    let normal = (x: 0.34, y: 0.94)
    let ribbonHalfWidth = shortest * 0.045

    // One soft gold glow, also off-center so it does not wash out the copy.
    let glowCenter = (x: 0.78 * w, y: 0.20 * h)
    let glowRadius = shortest * 0.46

    for y in 0..<height {
        for x in 0..<width {
            let px = Double(x) + 0.5
            let py = Double(y) + 0.5

            // Diagonal cream-brown gradient, sRGB values from the channel.
            let t = min(max(((px / w) + (py / h)) / 2, 0), 1)
            var color = (
                r: Double(darkStart.r) + (Double(darkEnd.r) - Double(darkStart.r)) * t,
                g: Double(darkStart.g) + (Double(darkEnd.g) - Double(darkStart.g)) * t,
                b: Double(darkStart.b) + (Double(darkEnd.b) - Double(darkStart.b)) * t
            )

            for item in ribbons {
                let dx = px - item.center.x * w
                let dy = py - item.center.y * h
                let along = abs(dx * direction.x + dy * direction.y)
                let distance = abs(dx * normal.x + dy * normal.y)
                // 1.5px feather keeps the long edge from aliasing. The short
                // segment ends also fade so they do not look cut off.
                let edge = min(max((ribbonHalfWidth + 1.5 - distance) / 3.0, 0), 1)
                let end = min(max((item.halfLength + 40 - along) / 80, 0), 1)
                let coverage = edge * end
                if coverage > 0 {
                    color = blend(
                        color,
                        (Double(ribbon.r), Double(ribbon.g), Double(ribbon.b)),
                        alpha: item.alpha * coverage
                    )
                }
            }

            let glowDistance = hypot(px - glowCenter.x, py - glowCenter.y)
            if glowDistance < glowRadius {
                let falloff = 1 - glowDistance / glowRadius
                let alpha = 0.06 * falloff * falloff
                color = blend(
                    color,
                    (Double(gold.r), Double(gold.g), Double(gold.b)),
                    alpha: alpha
                )
            }

            // A flat gradient with only 15 levels over 1920px would band;
            // the low-frequency corner ribbons and glow already add enough
            // variation here, and keeping the file under 400 KB rules out
            // per-pixel dithering.
            let index = y * bytesPerRow + x * 4
            pixels[index] = UInt8(min(max(color.r, 0), 255).rounded())
            pixels[index + 1] = UInt8(min(max(color.g, 0), 255).rounded())
            pixels[index + 2] = UInt8(min(max(color.b, 0), 255).rounded())
            pixels[index + 3] = 255
        }
    }
    return pixels
}

func writePNG(width: Int, height: Int, to url: URL) throws {
    let pixels = render(width: width, height: height)
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let image = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    ) else {
        throw NSError(domain: "BrandBackground", code: 1, userInfo: [NSLocalizedDescriptionKey: "CGImage failed"])
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "BrandBackground", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    try data.write(to: url, options: .atomic)
    let kb = Double(data.count) / 1024
    print(String(format: "%@  %.0f KB", url.path, kb))
    if data.count > 400 * 1024 {
        FileHandle.standardError.write(Data("warning: \(url.lastPathComponent) exceeds 400 KB\n".utf8))
    }
}

let output = NSString(string: "~/Pictures/GadgetCut/brand").expandingTildeInPath
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
try writePNG(
    width: 1920,
    height: 1080,
    to: URL(fileURLWithPath: output).appendingPathComponent("brand-bg-1920x1080.png")
)
try writePNG(
    width: 1080,
    height: 1920,
    to: URL(fileURLWithPath: output).appendingPathComponent("brand-bg-1080x1920.png")
)
