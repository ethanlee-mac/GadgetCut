import AVFoundation
import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Classification / probe

extension MediaKind {
    /// Classifies by UTType rather than a filename suffix, so `.mov`, `.m4v`
    /// and other movie containers are not mistaken for still images.
    static func detect(url: URL) -> MediaKind {
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .movie) {
            return .video
        }
        return .image
    }
}

/// Shared local-file probe used by import and the intro/outro picker.
enum MediaProbe {
    static func apply(to asset: inout MediaAsset) {
        guard let url = asset.fileURL else { return }
        switch asset.kind {
        case .image:
            guard let image = NSImage(contentsOf: url) else {
                asset.status = .failed
                return
            }
            if let rep = image.representations.first {
                asset.pixelWidth = rep.pixelsWide
                asset.pixelHeight = rep.pixelsHigh
            }
            asset.isLowResolution = max(asset.pixelWidth, asset.pixelHeight) < 400
        case .video:
            let avAsset = AVURLAsset(url: url)
            let seconds = CMTimeGetSeconds(avAsset.duration)
            asset.duration = seconds.isFinite ? seconds : 0
            if let track = avAsset.tracks(withMediaType: .video).first {
                let size = track.naturalSize.applying(track.preferredTransform)
                asset.pixelWidth = Int(abs(size.width))
                asset.pixelHeight = Int(abs(size.height))
            }
            asset.isLowResolution = max(asset.pixelWidth, asset.pixelHeight) < 720
        }
    }
}

extension MediaAsset {
    /// Ready asset for a file the user picked in Settings or the intro/outro
    /// picker. Probing happens once here so both entry points agree on size,
    /// duration and the low-resolution flag.
    static func fromFile(_ url: URL) -> MediaAsset {
        var asset = MediaAsset(kind: MediaKind.detect(url: url))
        asset.localPath = url.path
        asset.fileName = url.lastPathComponent
        asset.status = .ready
        MediaProbe.apply(to: &asset)
        return asset
    }
}

// MARK: - MediaLibrary

/// Resolves Pick media to local files. Remote assets are cached under
/// Application Support by URL hash.
@MainActor
final class MediaLibrary: ObservableObject {
    /// One instance for the whole app: the download cache is shared by every
    /// window, so the same image is fetched once.
    static let shared = MediaLibrary()

    @Published private(set) var progress: [UUID: Double] = [:]
    @Published private(set) var activeDownloads: Int = 0

    private let fileManager = FileManager.default
    private let session: URLSession
    private var imageCache: [String: NSImage] = [:]

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration)
    }

    var cacheDirectory: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("GadgetCut/media", isDirectory: true)
    }

    func prepareCache() {
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    // MARK: Resolve

    func resolve(_ asset: MediaAsset, allowDownload: Bool = true) async -> MediaAsset {
        var result = asset
        if let localPath = asset.localPath, fileManager.fileExists(atPath: localPath) {
            result.status = .ready
            probe(&result)
            return result
        }
        guard let remote = asset.remoteURL else {
            result.status = .failed
            return result
        }

        if let cached = cachedURL(for: remote), fileManager.fileExists(atPath: cached.path) {
            result.localPath = cached.path
            result.status = .ready
            probe(&result)
            DebugLogger.shared.cache("Media", "hit \(asset.displayName)")
            return result
        }

        guard allowDownload else {
            result.status = .pending
            return result
        }

        activeDownloads += 1
        defer { activeDownloads -= 1 }
        result.status = .downloading
        progress[asset.id] = 0
        do {
            let downloaded = try await download(remote: remote, id: asset.id)
            result.localPath = downloaded.path
            result.status = .ready
            probe(&result)
            DebugLogger.shared.info("Media", "downloaded \(asset.displayName) (\(result.dimensionsText))")
        } catch {
            result.status = .failed
            DebugLogger.shared.error("Media", "download failed \(asset.displayName): \(error.localizedDescription)")
        }
        progress[asset.id] = nil
        return result
    }

    /// Resolves every asset. `skipLowResolution` mirrors the import option: when
    /// it is off, a small image stays selected and only the warning strip tells
    /// the user about the quality cost.
    func resolveAll(_ product: Product, allowDownload: Bool, skipLowResolution: Bool = true) async -> Product {
        prepareCache()
        var updated = product
        for index in updated.media.indices {
            let asset = updated.media[index]
            var resolved = await resolve(asset, allowDownload: allowDownload)
            if skipLowResolution, resolved.isLowResolution {
                resolved.isSelected = false
            }
            updated.media[index] = resolved
        }
        return updated
    }

    // MARK: Download

    private func download(remote: String, id: UUID) async throws -> URL {
        guard let url = URL(string: remote), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw AppError(.asset, 1, messageKey: "error.asset.url", detail: remote)
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        if url.host?.contains("aliexpress") == true {
            request.setValue("https://www.aliexpress.com/", forHTTPHeaderField: "Referer")
        }

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AppError(.asset, 1, messageKey: "error.asset.download", detail: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        let expected = http.expectedContentLength
        var data = Data()
        data.reserveCapacity(expected > 0 ? Int(expected) : 1_048_576)
        var lastReported = 0.0
        for try await byte in bytes {
            data.append(byte)
            if expected > 0, data.count % 32_768 == 0 {
                let value = Double(data.count) / Double(expected)
                if value - lastReported > 0.05 {
                    lastReported = value
                    progress[id] = value
                }
            }
        }

        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
        let name = Self.hash(remote) + "." + ext
        let destination = cacheDirectory.appendingPathComponent(name)
        try data.write(to: destination, options: .atomic)
        progress[id] = 1
        return destination
    }

    private func cachedURL(for remote: String) -> URL? {
        guard let url = URL(string: remote) else { return nil }
        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
        return cacheDirectory.appendingPathComponent(Self.hash(remote) + "." + ext)
    }

    // MARK: Probe

    private func probe(_ asset: inout MediaAsset) {
        MediaProbe.apply(to: &asset)
    }

    // MARK: Images

    func image(for asset: MediaAsset) -> NSImage? {
        guard let url = asset.fileURL else { return nil }
        if let cached = imageCache[url.path] { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        imageCache[url.path] = image
        return image
    }

    func thumbnail(for asset: MediaAsset, maxPixel: Int = 480) -> NSImage? {
        guard let source = image(for: asset) else { return nil }
        let longest = max(source.size.width, source.size.height)
        guard longest > CGFloat(maxPixel) else { return source }
        let scale = CGFloat(maxPixel) / longest
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        let thumb = NSImage(size: size)
        thumb.lockFocus()
        source.draw(in: NSRect(origin: .zero, size: size))
        thumb.unlockFocus()
        return thumb
    }

    func videoThumbnail(for asset: MediaAsset) -> NSImage? {
        guard let url = asset.fileURL else { return nil }
        let key = "video:" + url.path
        if let cached = imageCache[key] { return cached }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        for seconds in [1.0, 0.0] {
            guard let cg = try? generator.copyCGImage(
                at: CMTime(seconds: seconds, preferredTimescale: 600),
                actualTime: nil
            ) else { continue }
            let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            imageCache[key] = image
            return image
        }
        return nil
    }

    nonisolated static func hash(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
