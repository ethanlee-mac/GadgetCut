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

// MARK: - User additions

/// What the 수집 screen hands to `AppModel.addMedia`: a file the user picked or
/// dropped, a bitmap dragged out of a browser, or a picture link dragged out of
/// a page (some sites only offer the URL).
enum MediaAddition {
    case file(URL)
    case image(Data)
    case remote(URL)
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

// MARK: - Download progress

/// What still has to come over the network for an import. Cached files and
/// files already inside the package are not counted, so the totals the user
/// sees describe the real download, not the whole gallery.
struct MediaDownloadPlan: Equatable {
    var images = 0
    var videos = 0
    /// Files already on disk (package or cache). Shown to explain why the
    /// download totals can be smaller than the gallery.
    var reused = 0

    var total: Int { images + videos }
    var isEmpty: Bool { total == 0 }
}

/// Live counters for one import batch. Kept as a value type so the view can
/// read a consistent snapshot and the library can publish it at a throttled
/// rate instead of once per byte.
struct MediaDownloadStats: Equatable {
    var plannedImages: Int
    var plannedVideos: Int
    var finishedImages = 0
    var finishedVideos = 0
    var failed = 0
    /// Files the package or the cache already had.
    var reused = 0

    var currentName = ""
    var currentFraction: Double = 0
    /// Bytes already written for finished files plus the current file.
    var transferredBytes: Int64 = 0
    var currentBytes: Int64 = 0
    var currentExpected: Int64 = 0
    /// Smoothed bytes per second over the last few samples.
    var bytesPerSecond: Double = 0

    var startedAt: Date
    private var lastSampleAt: Date?
    private var lastSampleBytes: Int64 = 0

    var total: Int { plannedImages + plannedVideos }
    var finished: Int { finishedImages + finishedVideos + failed }
    var remaining: Int { max(total - finished, 0) }
    var isActive: Bool { finished < total }

    /// Items are the unit of progress. A file's own byte fraction fills the
    /// gap while it downloads, so the bar moves instead of sitting still
    /// between two files.
    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, (Double(finished) + currentFraction) / Double(total))
    }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        max(0, now.timeIntervalSince(startedAt))
    }

    /// Item-based estimate. Byte sizes of files that have not started are
    /// unknown, so an average per finished item is the only honest estimate.
    func etaSeconds(at now: Date = Date()) -> TimeInterval? {
        guard finished > 0, total > finished else { return nil }
        let perItem = elapsed(at: now) / Double(finished)
        return perItem * Double(total - finished)
    }

    mutating func beginFile(name: String) {
        currentName = name
        currentFraction = 0
        currentBytes = 0
        currentExpected = 0
    }

    mutating func noteProgress(received: Int64, expected: Int64, now: Date) {
        currentBytes = received
        currentExpected = expected
        currentFraction = expected > 0 ? min(1, Double(received) / Double(expected)) : 0

        let overall = transferredBytes + received
        guard let last = lastSampleAt else {
            lastSampleAt = now
            lastSampleBytes = overall
            return
        }
        let interval = now.timeIntervalSince(last)
        guard interval >= 0.5 else { return }
        let instant = Double(max(0, overall - lastSampleBytes)) / interval
        bytesPerSecond = bytesPerSecond > 0 ? bytesPerSecond * 0.6 + instant * 0.4 : instant
        lastSampleAt = now
        lastSampleBytes = overall
    }

    mutating func finishFile(kind: MediaKind, bytes: Int64) {
        transferredBytes += bytes
        currentBytes = 0
        currentExpected = 0
        currentFraction = 0
        currentName = ""
        switch kind {
        case .image: finishedImages += 1
        case .video: finishedVideos += 1
        }
    }

    mutating func failFile(kind: MediaKind) {
        failed += 1
        currentBytes = 0
        currentExpected = 0
        currentFraction = 0
        currentName = ""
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
    /// Non-nil only while an import batch is downloading. Views use this to
    /// show real per-kind counts, bytes and an ETA instead of a spinner.
    @Published private(set) var downloadStats: MediaDownloadStats?
    private var batchToken: UUID?

    private let fileManager = FileManager.default

    // MARK: User additions

    /// True when a dropped path is something the timeline can play: a still or
    /// a movie, judged by UTType rather than by extension.
    static func isSupportedFile(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
    }

    /// Copies a file the user dropped or picked into the shared media cache.
    /// The project keeps the copy, so moving the source later cannot break the
    /// import or the export, and a repeated drop reuses the same bytes.
    func importFile(at url: URL) throws -> MediaAsset {
        prepareCache()
        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension.lowercased()
        let destination = cacheDirectory.appendingPathComponent("manual-\(Self.hash(url.path)).\(ext)")
        if !fileManager.fileExists(atPath: destination.path) {
            try fileManager.copyItem(at: url, to: destination)
        }
        var asset = MediaAsset.fromFile(destination)
        asset.fileName = url.lastPathComponent
        return asset
    }

    /// Same contract for a picture dragged out of a browser, where only the
    /// bitmap is offered. The cache file is named by content hash, so the same
    /// picture dropped twice does not grow the cache.
    func importImageData(_ data: Data, fileExtension: String = "png") throws -> MediaAsset {
        prepareCache()
        let ext = fileExtension.isEmpty ? "png" : fileExtension.lowercased()
        let key = Self.hash(data)
        let destination = cacheDirectory.appendingPathComponent("drag-\(key).\(ext)")
        if !fileManager.fileExists(atPath: destination.path) {
            try data.write(to: destination)
        }
        var asset = MediaAsset.fromFile(destination)
        asset.fileName = "image-\(key.prefix(6)).\(ext)"
        return asset
    }
    private let session: URLSession
    private var imageCache: [String: NSImage] = [:]
    private var lastTransferNote = Date.distantPast
    /// Tests point this at a scratch folder so a run never touches the real
    /// cache the app and the user's exports share.
    private let cacheRoot: URL?

    init(cacheRoot: URL? = nil) {
        self.cacheRoot = cacheRoot
        let configuration = URLSessionConfiguration.default
        // A 5–15 MB product video over a tethered LTE link can need minutes.
        // The old 30/120s pair aborted mid-transfer and left the scene without
        // its clip, so allow a long stall budget but keep the per-request
        // timeout short enough to retry a dead connection quickly.
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 600
        configuration.waitsForConnectivity = true
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration)
    }

    var cacheDirectory: URL {
        if let cacheRoot { return cacheRoot }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("GadgetCut/media", isDirectory: true)
    }

    func prepareCache() {
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    // MARK: Batch progress

    /// True when resolving this asset would need the network: no local file,
    /// no cache hit and a remote URL. Cached gallery items are not re-counted
    /// in the download totals.
    func needsDownload(_ asset: MediaAsset) -> Bool {
        if let localPath = asset.localPath, fileManager.fileExists(atPath: localPath) {
            return false
        }
        guard let remote = asset.remoteURL else { return false }
        if let cached = cachedURL(for: remote), fileManager.fileExists(atPath: cached.path) {
            return false
        }
        return true
    }

    func downloadPlan(for assets: [MediaAsset]) -> MediaDownloadPlan {
        var plan = MediaDownloadPlan()
        for asset in assets {
            if needsDownload(asset) {
                switch asset.kind {
                case .image: plan.images += 1
                case .video: plan.videos += 1
                }
            } else if asset.remoteURL != nil {
                plan.reused += 1
            }
        }
        return plan
    }

    /// Starts publishing counters for one import. Returns nil when everything
    /// is already on disk, which lets the view skip the download panel.
    @discardableResult
    func beginBatch(plan: MediaDownloadPlan, startedAt: Date = Date()) -> UUID? {
        guard !plan.isEmpty else {
            downloadStats = nil
            batchToken = nil
            return nil
        }
        let token = UUID()
        batchToken = token
        downloadStats = MediaDownloadStats(
            plannedImages: plan.images,
            plannedVideos: plan.videos,
            reused: plan.reused,
            startedAt: startedAt
        )
        return token
    }

    /// Clears only if this is still the active batch. A newer import keeps its
    /// stats when an older task finishes late.
    func endBatch(_ token: UUID) {
        guard batchToken == token else { return }
        batchToken = nil
        downloadStats = nil
    }

    private func mutateStats(_ body: (inout MediaDownloadStats) -> Void) {
        guard var stats = downloadStats else { return }
        body(&stats)
        downloadStats = stats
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
        mutateStats { $0.beginFile(name: asset.displayName) }
        do {
            let downloaded = try await download(remote: remote, id: asset.id)
            mutateStats { $0.finishFile(kind: asset.kind, bytes: downloaded.bytes) }
            result.localPath = downloaded.url.path
            result.status = .ready
            probe(&result)
            DebugLogger.shared.info("Media", "downloaded \(asset.displayName) (\(result.dimensionsText))")
        } catch {
            mutateStats { $0.failFile(kind: asset.kind) }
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

    /// A failed HTTP response. 408/429/5xx are worth retrying; 404 is not, so
    /// the caller moves on to the next URL candidate.
    private struct HTTPStatusError: Error {
        let code: Int
        var isTransient: Bool {
            code == 408 || code == 429 || (500...599).contains(code)
        }
    }

    /// Per-task progress delegate. `URLSessionDownloadTask` writes straight to
    /// disk, so a 10 MB clip costs a handful of callbacks instead of ten
    /// million byte-by-byte awaits through `AsyncBytes`.
    private final class TransferDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate {
        let onProgress: (Int64, Int64) -> Void

        init(onProgress: @escaping (Int64, Int64) -> Void) {
            self.onProgress = onProgress
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            onProgress(totalBytesWritten, totalBytesExpectedToWrite)
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            // The completion-handler download owns the temp file; nothing to
            // do here, but the protocol member must exist.
        }
    }

    /// Downloads with retries. AliExpress serves an `-h265-hd` rendition when
    /// `definition=h265` is on the URL; that rendition occasionally stalls, so
    /// the h264 and plain URLs are tried before giving up.
    private func download(remote: String, id: UUID) async throws -> (url: URL, bytes: Int64) {
        let candidates = Self.downloadCandidates(for: remote)
        var lastError: Error?
        for (index, candidate) in candidates.enumerated() {
            if index > 0 {
                DebugLogger.shared.info("Media", "fallback \(index + 1)/\(candidates.count) \(candidate)")
            }
            var attempt = 0
            while attempt < 2 {
                attempt += 1
                do {
                    return try await transfer(candidate, original: remote, id: id)
                } catch {
                    lastError = error
                    guard Self.isTransient(error) else { break }
                    DebugLogger.shared.warn(
                        "Media",
                        "retry \(attempt + 1) for \(URL(string: candidate)?.lastPathComponent ?? candidate): \(error.localizedDescription)"
                    )
                    if attempt < 2 {
                        try? await Task.sleep(nanoseconds: UInt64(800_000_000 * attempt))
                    }
                }
            }
        }
        throw lastError ?? AppError(.asset, 1, messageKey: "error.asset.url", detail: remote)
    }

    private static func isTransient(_ error: Error) -> Bool {
        if let status = error as? HTTPStatusError { return status.isTransient }
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet,
             .internationalRoamingOff, .callIsActive, .dataNotAllowed:
            return true
        default:
            return false
        }
    }

    /// URL candidates in the order they are tried. Non-AliExpress URLs are
    /// used as-is.
    static func downloadCandidates(for remote: String) -> [String] {
        guard let components = URLComponents(string: remote),
              components.host?.contains("aliexpress") == true,
              components.query?.contains("definition=") == true else {
            return [remote]
        }
        var candidates = [remote]
        for definition in ["h264"] {
            var swapped = components
            swapped.queryItems = (components.queryItems ?? []).map { item in
                item.name == "definition"
                    ? URLQueryItem(name: "definition", value: definition)
                    : item
            }
            if let value = swapped.url?.absoluteString, !candidates.contains(value) {
                candidates.append(value)
            }
        }
        var stripped = components
        stripped.queryItems = (components.queryItems ?? []).filter { $0.name != "definition" }
        if let value = stripped.url?.absoluteString, !candidates.contains(value) {
            candidates.append(value)
        }
        return candidates
    }

    private func transfer(_ remote: String, original: String, id: UUID) async throws -> (url: URL, bytes: Int64) {
        guard let url = URL(string: remote), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw AppError(.asset, 1, messageKey: "error.asset.url", detail: remote)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        if url.host?.contains("aliexpress") == true {
            request.setValue("https://www.aliexpress.com/", forHTTPHeaderField: "Referer")
        }

        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
        let destination = cacheDirectory.appendingPathComponent(Self.hash(original) + "." + ext)
        prepareCache()

        let delegate = TransferDelegate { [weak self] received, expected in
            Task { @MainActor in
                self?.noteTransfer(id: id, received: received, expected: expected)
            }
        }

        let response = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URLResponse, Error>) in
            let task = session.downloadTask(with: request) { temp, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let temp, let response else {
                    continuation.resume(throwing: AppError(.asset, 1, messageKey: "error.asset.download", detail: remote))
                    return
                }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    continuation.resume(throwing: HTTPStatusError(code: http.statusCode))
                    return
                }
                // The temp file is deleted as soon as this handler returns, so
                // it has to be moved synchronously (no actor hop here).
                do {
                    try Self.moveDownloaded(temp, to: destination)
                    continuation.resume(returning: response)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            task.delegate = delegate
            task.resume()
        }

        let expected = (response as? HTTPURLResponse)?.expectedContentLength ?? 0
        let bytes = Self.fileSize(at: destination)
        mutateStats {
            $0.noteProgress(received: bytes, expected: expected > 0 ? expected : bytes, now: Date())
        }
        progress[id] = 1
        return (destination, bytes)
    }

    private nonisolated static func moveDownloaded(_ temp: URL, to destination: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            try manager.removeItem(at: destination)
        }
        try manager.moveItem(at: temp, to: destination)
    }

    private nonisolated static func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Progress callback from the download delegate, throttled so SwiftUI is
    /// not re-rendered for every packet.
    private func noteTransfer(id: UUID, received: Int64, expected: Int64) {
        let now = Date()
        guard now.timeIntervalSince(lastTransferNote) >= 0.2 else { return }
        lastTransferNote = now
        mutateStats { $0.noteProgress(received: received, expected: expected, now: now) }
        guard expected > 0 else { return }
        progress[id] = min(1, Double(received) / Double(expected))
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

    nonisolated static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
