#!/usr/bin/env swift
//
// Generates the optional seamless brand loop videos used by the intro/outro
// picker. The app never bundles these files; they are written outside the
// repository so the user can choose them in Finish > Intro / Outro.
//
//   swift tools/brand/make-brand-loops.swift
//
// Output:
//   ~/Pictures/GadgetCut/brand/brand-loop-1920x1080.mp4
//   ~/Pictures/GadgetCut/brand/brand-loop-1080x1920.mp4
//
// Spec: 2.5 s H.264, 30 fps, no audio. The outro card is 2.5 s and the intro
// card 2.0 s, so a single pass covers both. All motion is periodic in the loop
// length, so the last frame flows back into the first when the clip is longer
// than the card and loops.
//
// Palette and geometry match tools/brand/make-brand-backgrounds.swift
// (#241A16 -> #33261F, ribbon #E86A5F at 10%, gold #E9A13B at 6%) so the
// animated loop reads as the same brand card as the stills. Motion is a slow
// normal-direction drift plus an alpha/glow breath. No text or logo:
// FrameComposer draws the card copy on top.

import AVFoundation
import AppKit
import CoreGraphics

let ribbon = (r: 0xE8, g: 0x6A, b: 0x5F)
let gold = (r: 0xE9, g: 0xA1, b: 0x3B)
let darkStart = (r: 0x24, g: 0x1A, b: 0x16)
let darkEnd = (r: 0x33, g: 0x26, b: 0x1F)

let duration = 2.5
let fps = 30
let frameCount = Int((duration * Double(fps)).rounded())

func color(_ c: (r: Int, g: Int, b: Int), alpha: CGFloat) -> CGColor {
    CGColor(
        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        components: [CGFloat(c.r) / 255, CGFloat(c.g) / 255, CGFloat(c.b) / 255, alpha]
    )!
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// Draws one loop frame in a top-left origin coordinate space.
func drawFrame(in ctx: CGContext, width: Int, height: Int, t: Double) {
    let w = CGFloat(width)
    let h = CGFloat(height)
    let shortest = min(w, h)
    let phase = 2 * Double.pi * t

    // Bitmap contexts start bottom-left; flip so the composition matches the
    // still PNG backgrounds (ribbon near the top-right corner).
    ctx.saveGState()
    ctx.translateBy(x: 0, y: h)
    ctx.scaleBy(x: 1, y: -1)

    // Base diagonal gradient.
    let base = CGGradient(
        colorsSpace: sRGB,
        colors: [color(darkStart, alpha: 1), color(darkEnd, alpha: 1)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(base, start: .zero, end: CGPoint(x: w, y: h), options: [])

    // Two short diagonal ribbons hugging opposite corners. Limiting each
    // segment keeps the central safe area clear for the card copy. Geometry
    // and base alpha mirror the still backgrounds; only drift and breathe.
    let direction = (x: 0.94, y: -0.34)
    let normal = (x: 0.34, y: 0.94)
    let angle = atan2(direction.y, direction.x)
    let ribbonHalfWidth = shortest * 0.045
    let ribbonLength = shortest * 0.56

    let ribbons: [(center: (x: Double, y: Double), phase: Double)] = [
        ((0.80, 0.10), 0),
        ((0.20, 0.90), .pi),
    ]

    for item in ribbons {
        let drift = CGFloat(sin(phase + item.phase)) * shortest * 0.010
        let center = CGPoint(
            x: CGFloat(item.center.x) * w + drift * normal.x,
            y: CGFloat(item.center.y) * h + drift * normal.y
        )
        let alpha = 0.10 + 0.04 * sin(phase + item.phase)
        drawRibbon(
            in: ctx,
            center: center,
            length: ribbonLength,
            halfWidth: ribbonHalfWidth,
            angle: angle,
            alpha: CGFloat(alpha),
            endFade: shortest * 0.074
        )
    }

    // One warm glow, off-center so it never washes out the headline.
    let glowRadius = shortest * 0.46 * (1 + 0.035 * CGFloat(sin(phase)))
    let glowCenter = CGPoint(
        x: 0.78 * w + CGFloat(cos(phase)) * w * 0.006,
        y: 0.20 * h + CGFloat(sin(phase)) * h * 0.006
    )
    let glowAlpha = CGFloat(0.06 + 0.025 * sin(phase))
    let glow = CGGradient(
        colorsSpace: sRGB,
        colors: [color(gold, alpha: glowAlpha), color(gold, alpha: 0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        glow,
        startCenter: glowCenter,
        startRadius: 0,
        endCenter: glowCenter,
        endRadius: glowRadius,
        options: []
    )

    ctx.restoreGState()
}

func drawRibbon(
    in ctx: CGContext,
    center: CGPoint,
    length: CGFloat,
    halfWidth: CGFloat,
    angle: CGFloat,
    alpha: CGFloat,
    endFade: CGFloat
) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    // The bitmap context is flipped, so a +angle rotation here maps back to
    // the stills' top-left direction (0.94, -0.34): ribbons lean up-right.
    ctx.rotate(by: angle)

    // Draw the band in its own layer so the end fade below only erases the
    // ribbon, not the base gradient underneath.
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    let rect = CGRect(x: -length / 2, y: -halfWidth, width: length, height: halfWidth * 2)
    ctx.setFillColor(color(ribbon, alpha: alpha))
    ctx.fill(rect)

    // Fade both short ends the way the still backgrounds do (about 80 px at
    // 1080p), so the moving segment never shows a hard cut-off.
    let fade = min(endFade, length * 0.3)
    let f = fade / length
    let fadeGradient = CGGradient(
        colorsSpace: sRGB,
        colors: [
            color((r: 0, g: 0, b: 0), alpha: 1),
            color((r: 0, g: 0, b: 0), alpha: 0),
            color((r: 0, g: 0, b: 0), alpha: 0),
            color((r: 0, g: 0, b: 0), alpha: 1),
        ] as CFArray,
        locations: [0, f, 1 - f, 1]
    )!
    ctx.setBlendMode(.destinationOut)
    ctx.drawLinearGradient(
        fadeGradient,
        start: CGPoint(x: -length / 2, y: 0),
        end: CGPoint(x: length / 2, y: 0),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

func makeContext(width: Int, height: Int, data: UnsafeMutableRawPointer, bytesPerRow: Int) -> CGContext? {
    CGContext(
        data: data,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: sRGB,
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )
}

func writeLoop(width: Int, height: Int, to url: URL) throws {
    try? FileManager.default.removeItem(at: url)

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
        throw writer.error ?? NSError(domain: "BrandLoop", code: 1)
    }
    writer.startSession(atSourceTime: .zero)
    guard let pool = adaptor.pixelBufferPool else {
        throw NSError(domain: "BrandLoop", code: 2, userInfo: [NSLocalizedDescriptionKey: "pixel buffer pool missing"])
    }

    for frame in 0..<frameCount {
        while !input.isReadyForMoreMediaData {
            usleep(2_000)
        }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else {
            throw NSError(domain: "BrandLoop", code: 3, userInfo: [NSLocalizedDescriptionKey: "pixel buffer alloc failed"])
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let data = CVPixelBufferGetBaseAddress(buffer),
              let ctx = makeContext(
                  width: width,
                  height: height,
                  data: data,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer)
              ) else {
            throw NSError(domain: "BrandLoop", code: 4, userInfo: [NSLocalizedDescriptionKey: "context failed"])
        }
        ctx.setFillColor(color(darkStart, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        drawFrame(in: ctx, width: width, height: height, t: Double(frame) / Double(frameCount))

        let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? NSError(domain: "BrandLoop", code: 5, userInfo: [NSLocalizedDescriptionKey: "append failed"])
        }
    }

    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else {
        throw writer.error ?? NSError(domain: "BrandLoop", code: 6)
    }

    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let bytes = (attrs?[.size] as? Int) ?? 0
    print(String(format: "%@  %.1f s  %.1f MB", url.path, duration, Double(bytes) / 1024 / 1024))
}

/// Cheap seam check: frame 0 and frame `frameCount` are the same instant in a
/// periodic loop, so a rendered t=1 must match t=0.
func checkSeam(width: Int, height: Int) -> Double {
    let px = width * height * 4
    let a = UnsafeMutableRawPointer.allocate(byteCount: px, alignment: 16)
    let b = UnsafeMutableRawPointer.allocate(byteCount: px, alignment: 16)
    defer {
        a.deallocate()
        b.deallocate()
    }
    let ca = makeContext(width: width, height: height, data: a, bytesPerRow: width * 4)!
    let cb = makeContext(width: width, height: height, data: b, bytesPerRow: width * 4)!
    drawFrame(in: ca, width: width, height: height, t: 0)
    drawFrame(in: cb, width: width, height: height, t: 1)
    let pa = a.bindMemory(to: UInt8.self, capacity: px)
    let pb = b.bindMemory(to: UInt8.self, capacity: px)
    var sum = 0
    var maxDiff = 0
    for i in 0..<px {
        let d = abs(Int(pa[i]) - Int(pb[i]))
        sum += d
        maxDiff = max(maxDiff, d)
    }
    return Double(sum) / Double(px)
}

let output = NSString(string: "~/Pictures/GadgetCut/brand").expandingTildeInPath
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)

let seam = checkSeam(width: 256, height: 144)
guard seam < 0.01 else {
    FileHandle.standardError.write(Data("error: loop seam mismatch (mean diff \(seam))\n".utf8))
    exit(1)
}
print(String(format: "loop seam: mean diff %.4f", seam))

try writeLoop(
    width: 1920,
    height: 1080,
    to: URL(fileURLWithPath: output).appendingPathComponent("brand-loop-1920x1080.mp4")
)
try writeLoop(
    width: 1080,
    height: 1920,
    to: URL(fileURLWithPath: output).appendingPathComponent("brand-loop-1080x1920.mp4")
)
