import AppKit
import AVFoundation
import CoreImage
import Foundation

// MARK: - Manifest

struct Manifest: Codable {
    let width: Int
    let height: Int
    let fps: Int
    let title: String
    let price: String
    let badge: String
    let scenes: [SceneSpec]
    let output: String
}

struct SceneSpec: Codable {
    let image: String?
    let video: String?
    let videoStart: Double?
    let text: String
    let keyword: String?
    let duration: Double
}

struct TimedScene {
    let spec: SceneSpec
    let start: Double
    let end: Double
    var duration: Double { end - start }
}

// MARK: - Renderer

enum RenderError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self {
        case .message(let m): return m
        }
    }
}

func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
}

final class Renderer {
    let manifest: Manifest
    let outputURL: URL
    let width: Int
    let height: Int
    let fps: Int
    let totalDuration: Double
    let timedScenes: [TimedScene]

    private var imageCache: [String: NSImage] = [:]
    private var blurCache: [String: NSImage] = [:]
    private var videoSources: [Int: VideoSource] = [:]
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private let bg = NSColor(calibratedRed: 0.043, green: 0.043, blue: 0.063, alpha: 1)
    private let cardBG = NSColor(calibratedRed: 0.063, green: 0.063, blue: 0.086, alpha: 1)
    private let accent = NSColor(calibratedRed: 0.427, green: 0.369, blue: 0.973, alpha: 1)
    private let yellow = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.0, alpha: 1)

    init(manifest: Manifest, outputURL: URL) {
        self.manifest = manifest
        self.outputURL = outputURL
        self.width = manifest.width
        self.height = manifest.height
        self.fps = manifest.fps
        var t = 0.0
        var timed: [TimedScene] = []
        for s in manifest.scenes {
            timed.append(TimedScene(spec: s, start: t, end: t + s.duration))
            t += s.duration
        }
        self.timedScenes = timed
        self.totalDuration = t
    }

    func run() throws {
        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 14_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
                AVVideoAllowFrameReorderingKey: true
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        guard writer.canAdd(input) else { throw RenderError.message("video input 거부") }
        writer.add(input)
        guard writer.startWriting() else { throw RenderError.message("startWriting 실패: \(writer.error?.localizedDescription ?? "")") }
        writer.startSession(atSourceTime: .zero)

        let frameCount = Int(ceil(totalDuration * Double(fps)))
        let started = Date()
        for f in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                usleep(500)
            }
            guard let pool = adaptor.pixelBufferPool else { throw RenderError.message("pixelBufferPool 없음") }
            var pb: CVPixelBuffer?
            let r = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard r == kCVReturnSuccess, let buffer = pb else { throw RenderError.message("pixel buffer 생성 실패") }
            let time = Double(f) / Double(fps)
            autoreleasepool {
                drawFrame(buffer, at: time)
            }
            let pts = CMTime(value: Int64(f), timescale: Int32(fps))
            guard adaptor.append(buffer, withPresentationTime: pts) else {
                throw RenderError.message("append 실패 frame \(f): \(writer.error?.localizedDescription ?? "")")
            }
            if f % 60 == 0 {
                let elapsed = Date().timeIntervalSince(started)
                print("frame \(f)/\(frameCount) t=\(String(format: "%.2f", time))s wall=\(String(format: "%.1f", elapsed))s rss=\(String(format: "%.0f", residentMB()))MB")
            }
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        guard writer.status == .completed else {
            throw RenderError.message("writer 실패: \(writer.error?.localizedDescription ?? "unknown")")
        }
        let elapsed = Date().timeIntervalSince(started)
        print("done \(frameCount) frames in \(String(format: "%.2f", elapsed))s (\(String(format: "%.1f", Double(frameCount)/elapsed)) fps)")
    }

    // MARK: frame

    private func drawFrame(_ buffer: CVPixelBuffer, at time: Double) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let ctx = CGContext(
            data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }

        ctx.setFillColor(bg.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // CVPixelBuffer 메모리는 top-down, CGContext 기본 좌표는 bottom-up.
        // 메모리 방향에 맞게 CG 좌표계를 한 번 뒤집은 뒤 AppKit(flipped: true)을 얹는다.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        guard let idx = index(at: time) else {
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        let scene = timedScenes[idx]
        let local = max(0, min(scene.duration, time - scene.start))
        let crossfade = 0.25
        if idx > 0 && local < crossfade {
            let prev = timedScenes[idx - 1]
            drawScene(prev, index: idx - 1, localTime: max(0, prev.duration - 0.001), overall: time, alpha: 1)
            // AppKit 그리기는 전역 알파를 덮어쓸 수 있으므로 투명도 레이어로 감싼다.
            ctx.setAlpha(local / crossfade)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawScene(scene, index: idx, localTime: local, overall: time, alpha: 1)
            ctx.endTransparencyLayer()
            ctx.setAlpha(1)
        } else {
            drawScene(scene, index: idx, localTime: local, overall: time, alpha: 1)
        }
        // 자막·카운터·진행바는 장면 알파와 무관하게 항상 선명하게 한 번만 그린다.
        drawSubtitle(scene.spec, localTime: local, alpha: 1)
        drawCounter(sceneIndex: idx, alpha: 1)
        drawProgress(overall: time, alpha: 1)
        pruneVideoSources(current: idx, keepPrevious: idx > 0 && local < crossfade)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func index(at time: Double) -> Int? {
        if time < 0 { return 0 }
        if let i = timedScenes.firstIndex(where: { time >= $0.start && time < $0.end }) { return i }
        return timedScenes.isEmpty ? nil : timedScenes.count - 1
    }

    // MARK: scene

    private func drawScene(_ scene: TimedScene, index: Int, localTime: Double, overall: Double, alpha: CGFloat) {
        let p = max(0, min(1, localTime / max(0.001, scene.duration)))
        let spec = scene.spec

        var hero: NSImage?
        var background: NSImage?
        if spec.video != nil {
            if let source = videoSource(index: index, spec: spec) {
                hero = source.image(at: localTime)
            }
        } else if let path = spec.image {
            hero = loadImage(path)
            background = blurImage(path)
        }
        guard let image = hero else { return }

        // 배경: 이미지 장면만 블러 배경을 깐다. 영상 장면은 카드에 집중하도록 어둡게 비운다.
        if let bg = background {
            drawFilled(bg, in: CGRect(x: 0, y: 0, width: width, height: height),
                       scale: 1.08 + 0.02 * p, fraction: 0.55 * alpha)
        }
        NSColor(calibratedWhite: 0.02, alpha: 0.55 * alpha).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: width, height: height)).fill()

        drawTopBar(alpha: alpha)
        drawTitle(alpha: alpha)
        drawPrice(alpha: alpha)
        drawHero(image, progress: p, alpha: alpha)
    }

    // MARK: layout helpers

    private var isPortrait: Bool { height > width }
    private var margin: CGFloat { isPortrait ? 60 : 96 }

    private var titleRect: CGRect {
        isPortrait
            ? CGRect(x: margin, y: 130, width: CGFloat(width) - margin * 2, height: 160)
            : CGRect(x: margin, y: 76, width: CGFloat(width) - margin * 2 - 360, height: 96)
    }
    private var titleFont: CGFloat { isPortrait ? 44 : 34 }
    private var priceRect: CGRect {
        isPortrait
            ? CGRect(x: margin, y: 306, width: 300, height: 56)
            : CGRect(x: CGFloat(width) - margin - 320, y: 78, width: 320, height: 52)
    }
    private var heroMax: CGSize {
        isPortrait
            ? CGSize(width: CGFloat(width) - margin * 2, height: 760)
            : CGSize(width: CGFloat(width) - margin * 2 - 200, height: 560)
    }
    private var heroCenterY: CGFloat { isPortrait ? 830 : 470 }
    private var subtitleRect: CGRect {
        isPortrait
            ? CGRect(x: margin, y: 1340, width: CGFloat(width) - margin * 2, height: 220)
            : CGRect(x: 120, y: 782, width: CGFloat(width) - 240, height: 150)
    }
    private var subtitleFont: CGFloat { isPortrait ? 64 : 58 }
    private var counterY: CGFloat { isPortrait ? 1600 : 1016 }
    private var topBarY: CGFloat { isPortrait ? 62 : 30 }

    private func cardRect(for image: NSImage) -> CGRect {
        let s = image.size
        guard s.width > 0, s.height > 0 else { return .zero }
        let fit = min(heroMax.width / s.width, heroMax.height / s.height)
        let w = s.width * fit
        let h = s.height * fit
        return CGRect(x: (CGFloat(width) - w) / 2, y: heroCenterY - h / 2, width: w, height: h)
    }

    // MARK: drawing

    private func drawTopBar(alpha: CGFloat) {
        let label = NSAttributedString(string: "GADGETCUT", attributes: [
            .font: NSFont.systemFont(ofSize: 20, weight: .heavy),
            .foregroundColor: accent.withAlphaComponent(0.95 * alpha),
            .kern: 3.0
        ])
        label.draw(at: NSPoint(x: margin, y: topBarY))
        let badge = NSAttributedString(string: manifest.badge, attributes: [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.55 * alpha)
        ])
        let bw = badge.size().width
        badge.draw(at: NSPoint(x: CGFloat(width) - margin - bw, y: topBarY + 2))
    }

    private func drawTitle(alpha: CGFloat) {
        drawFittedText(
            manifest.title, in: titleRect, maxFont: titleFont, minFont: 22,
            weight: .semibold, color: NSColor.white.withAlphaComponent(0.92 * alpha),
            stroke: 0, alignment: .left, keyword: nil, maxLines: 2, shadow: true
        )
    }

    private func drawPrice(alpha: CGFloat) {
        let rect = priceRect
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.black.withAlphaComponent(0.5 * alpha).setFill()
        path.fill()
        yellow.withAlphaComponent(0.55 * alpha).setStroke()
        path.lineWidth = 1.5
        path.stroke()
        drawFittedText(
            manifest.price, in: rect.insetBy(dx: 16, dy: 8), maxFont: 24, minFont: 16,
            weight: .bold, color: yellow.withAlphaComponent(0.98 * alpha),
            stroke: 0, alignment: .center, keyword: nil, maxLines: 1, shadow: false
        )
    }

    private func drawHero(_ image: NSImage, progress: Double, alpha: CGFloat) {
        let rect = cardRect(for: image)
        guard rect.width > 0 else { return }

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.65 * alpha)
        shadow.shadowBlurRadius = 38
        shadow.shadowOffset = NSSize(width: 0, height: 16)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        cardBG.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26).fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26).addClip()
        let scale = 1.0 + 0.07 * progress
        drawFilled(image, in: rect, scale: scale, fraction: alpha)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.12 * alpha).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 26, yRadius: 26)
        border.lineWidth = 1
        border.stroke()
    }

    private func drawSubtitle(_ spec: SceneSpec, localTime: Double, alpha: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        drawFittedText(
            spec.text, in: subtitleRect, maxFont: subtitleFont, minFont: 34,
            weight: .heavy, color: .white, stroke: 9, alignment: .center,
            keyword: spec.keyword, maxLines: 2, shadow: true
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCounter(sceneIndex: Int, alpha: CGFloat) {
        let s = String(format: "%02d / %02d", sceneIndex + 1, timedScenes.count)
        let a = NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.42 * alpha),
            .kern: 1.0
        ])
        let w = a.size().width
        a.draw(at: NSPoint(x: CGFloat(width) - margin - w, y: counterY))
    }

    private func drawProgress(overall: Double, alpha: CGFloat) {
        let p = max(0, min(1, overall / max(0.001, totalDuration)))
        let y = CGFloat(height) - 6
        NSColor.white.withAlphaComponent(0.10 * alpha).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: y, width: CGFloat(width), height: 3)).fill()
        accent.withAlphaComponent(0.95 * alpha).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: y, width: CGFloat(width) * p, height: 3)).fill()
    }

    // MARK: image

    private func loadImage(_ path: String) -> NSImage? {
        if let cached = imageCache[path] { return cached }
        guard let image = NSImage(contentsOfFile: path) else {
            print("image load 실패: \(path)")
            return nil
        }
        imageCache[path] = image
        return image
    }

    private func blurImage(_ path: String) -> NSImage? {
        if let cached = blurCache[path] { return cached }
        guard let image = loadImage(path),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let ci = CIImage(cgImage: cg)
        let extent = ci.extent
        let scale = 480.0 / max(extent.width, extent.height)
        let small = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 22]).cropped(to: small.extent)
        guard let out = ciContext.createCGImage(blurred, from: small.extent) else { return nil }
        let ns = NSImage(cgImage: out, size: NSSize(width: out.width, height: out.height))
        blurCache[path] = ns
        return ns
    }

    private func videoSource(index: Int, spec: SceneSpec) -> VideoSource? {
        if let existing = videoSources[index] { return existing }
        guard let path = spec.video,
              let source = VideoSource(path: path, start: spec.videoStart ?? 0, ciContext: ciContext) else {
            print("video open 실패: \(spec.video ?? "-") @\(spec.videoStart ?? 0)s")
            return nil
        }
        videoSources[index] = source
        return source
    }

    /// 현재 장면과 (크로스페이드 중일 때) 직전 장면의 디코더만 남긴다.
    private func pruneVideoSources(current: Int, keepPrevious: Bool) {
        let keep: Set<Int> = keepPrevious ? [current, current - 1] : [current]
        for key in videoSources.keys where !keep.contains(key) {
            videoSources.removeValue(forKey: key)
        }
    }

    private func drawFilled(_ image: NSImage, in rect: CGRect, scale: CGFloat, fraction: CGFloat) {
        let s = image.size
        guard s.width > 0, s.height > 0 else { return }
        let fill = max(rect.width / s.width, rect.height / s.height) * scale
        let w = s.width * fill
        let h = s.height * fill
        let r = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: fraction,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    // MARK: text

    private func drawFittedText(
        _ text: String, in rect: CGRect, maxFont: CGFloat, minFont: CGFloat,
        weight: NSFont.Weight, color: NSColor, stroke: CGFloat,
        alignment: NSTextAlignment, keyword: String?, maxLines: Int, shadow: Bool
    ) {
        var size = maxFont
        while size >= minFont {
            let display = balancedText(text, size: size, weight: weight, maxWidth: rect.width)
            let a = attributed(display, size: size, weight: weight, color: color, stroke: 0,
                               alignment: alignment, keyword: keyword, shadow: shadow)
            let h = a.boundingRect(
                with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height
            if h <= rect.height {
                if stroke > 0 {
                    let outline = outlined(display, size: size, weight: weight, stroke: stroke, alignment: alignment)
                    outline.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                }
                a.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                return
            }
            size -= 2
        }
        let display = balancedText(text, size: minFont, weight: weight, maxWidth: rect.width)
        let a = attributed(display, size: minFont, weight: weight, color: color, stroke: 0,
                           alignment: alignment, keyword: keyword, shadow: shadow)
        if stroke > 0 {
            let outline = outlined(display, size: minFont, weight: weight, stroke: stroke, alignment: alignment)
            outline.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        a.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }

    /// 한 줄에 안 들어가면 단어 경계에서 두 줄로 균형 있게 나눈다.
    /// (한국어 자동 줄바꿈이 한 단어만 다음 줄로 떨어뜨리는 것을 막는다.)
    private func balancedText(_ text: String, size: CGFloat, weight: NSFont.Weight, maxWidth: CGFloat) -> String {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        func width(_ s: String) -> CGFloat {
            NSAttributedString(string: s, attributes: [.font: font]).size().width
        }
        if width(text) <= maxWidth { return text }
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else { return text }
        var best: (text: String, score: CGFloat)?
        for i in 1..<words.count {
            let left = words[0..<i].joined(separator: " ")
            let right = words[i...].joined(separator: " ")
            let lw = width(left)
            let rw = width(right)
            guard lw <= maxWidth, rw <= maxWidth else { continue }
            let score = max(lw, rw)
            if best == nil || score < best!.score {
                best = (left + "\n" + right, score)
            }
        }
        return best?.text ?? text
    }

    /// 외곽선 전용 패스. 양수 strokeWidth는 채움 없이 테두리만 그린다.
    private func outlined(
        _ text: String, size: CGFloat, weight: NSFont.Weight, stroke: CGFloat, alignment: NSTextAlignment
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineSpacing = 3
        style.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor.black,
            .strokeColor: NSColor.black,
            .strokeWidth: stroke,
            .paragraphStyle: style
        ])
    }

    private func attributed(
        _ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor,
        stroke: CGFloat, alignment: NSTextAlignment, keyword: String?, shadow: Bool
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineSpacing = 3
        style.lineBreakMode = .byWordWrapping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        if stroke > 0 {
            attrs[.strokeColor] = NSColor.black
            attrs[.strokeWidth] = -stroke
        }
        if shadow {
            let sh = NSShadow()
            sh.shadowColor = NSColor.black.withAlphaComponent(0.7)
            sh.shadowBlurRadius = 8
            sh.shadowOffset = NSSize(width: 0, height: 3)
            attrs[.shadow] = sh
        }
        let a = NSMutableAttributedString(string: text, attributes: attrs)
        if let kw = keyword, !kw.isEmpty, let r = text.range(of: kw) {
            a.addAttribute(.foregroundColor, value: yellow, range: NSRange(r, in: text))
        }
        return a
    }
}

// MARK: - Video

/// 순차 렌더에 맞춘 영상 프레임 공급자. 프레임을 앞으로만 진행시키며 마지막 프레임을 캐시한다.
final class VideoSource {
    private let output: AVAssetReaderTrackOutput
    private let reader: AVAssetReader
    private let ciContext: CIContext
    private let start: Double
    private var lastImage: CGImage?
    private var lastTime: Double = -.greatestFiniteMagnitude
    private var finished = false

    init?(path: String, start: Double, ciContext: CIContext) {
        let asset = AVAsset(url: URL(fileURLWithPath: path))
        guard let track = asset.tracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: asset.duration
        )
        let settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        self.reader = reader
        self.output = output
        self.ciContext = ciContext
        self.start = start
    }

    deinit {
        if reader.status == .reading { reader.cancelReading() }
    }

    func image(at localTime: Double) -> NSImage? {
        while lastTime < localTime && !finished {
            guard let sample = output.copyNextSampleBuffer() else {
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
}

// MARK: - main

let args = CommandLine.arguments
func value(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

guard let manifestPath = value("--manifest") else {
    print("usage: RenderLab --manifest <json> [--out <mp4>]")
    exit(2)
}
let data = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
let manifest = try JSONDecoder().decode(Manifest.self, from: data)
let outPath = value("--out") ?? manifest.output
let outURL = URL(fileURLWithPath: outPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let renderer = Renderer(manifest: manifest, outputURL: outURL)
let started = Date()
do {
    try renderer.run()
    print("output \(outURL.path)")
    print("total \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
} catch {
    print("RENDER ERROR: \(error)")
    exit(1)
}
