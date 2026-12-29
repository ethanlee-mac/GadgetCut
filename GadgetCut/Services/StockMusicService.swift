import Foundation

// MARK: - StockMusicService

/// Searches royalty-free music for the BGM track.
///
/// The app never bundles music: tracks are fetched at runtime from the
/// Openverse API (Freesound, Wikimedia, …) and every result carries its
/// license and creator so the user can see what they are allowed to use.
/// The default filter only allows public-domain material (CC0 / PDM).
struct StockMusicService {
    struct Track: Identifiable, Equatable {
        let id: String
        let title: String
        let creator: String
        let license: String
        let licenseVersion: String
        /// Seconds.
        let duration: Double
        let provider: String
        /// Direct audio file.
        let streamURL: String
        /// Page the track can be traced back to.
        let landingURL: String

        var licenseLabel: String {
            license.uppercased() + (licenseVersion.isEmpty ? "" : " \(licenseVersion)")
        }

        var durationLabel: String {
            let total = Int(duration.rounded())
            return String(format: "%d:%02d", total / 60, total % 60)
        }
    }

    struct Response: Decodable {
        let results: [Item]
        let resultCount: Int

        enum CodingKeys: String, CodingKey {
            case results
            case resultCount = "result_count"
        }

        struct Item: Decodable {
            let id: String
            let title: String
            let creator: String?
            let license: String?
            let licenseVersion: String?
            let duration: Int?
            let provider: String?
            let url: String?
            let foreignLandingURL: String?

            enum CodingKeys: String, CodingKey {
                case id, title, creator, license, duration, provider, url
                case licenseVersion = "license_version"
                case foreignLandingURL = "foreign_landing_url"
            }
        }
    }

    /// Public domain only. Everything here can be used without attribution and
    /// without share-alike obligations.
    static let defaultLicenses = "cc0,pdm"

    private let session: URLSession

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        // Search is a small JSON call; a track download can be several MB.
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        return URLSession(configuration: configuration)
    }

    init(session: URLSession? = nil) {
        self.session = session ?? Self.makeSession()
    }

    private static func isTransient(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    private static func isRetryableStatus(_ status: Int) -> Bool {
        status == 429 || (500..<600).contains(status)
    }

    private static func mapNetworkError(_ error: Error, key: String, number: Int, category: ErrorCategory) -> Error {
        if error is CancellationError { return CancellationError() }
        if let appError = error as? AppError { return appError }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return CancellationError() }
            return AppError(category, number, messageKey: key, detail: urlError.localizedDescription)
        }
        return AppError(category, number, messageKey: key, detail: error.localizedDescription)
    }

    func search(query: String, licenses: String = StockMusicService.defaultLicenses) async throws -> [Track] {
        var components = URLComponents(string: "https://api.openverse.org/v1/audio/")
        // Anonymous requests accept at most 20 rows; anything larger is
        // rejected with HTTP 401 even though the key is only needed above 20.
        var items: [URLQueryItem] = [
            URLQueryItem(name: "page_size", value: "20")
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "q", value: trimmed))
        }
        if !licenses.isEmpty {
            items.append(URLQueryItem(name: "license", value: licenses))
        }
        components?.queryItems = items

        guard let url = components?.url else {
            throw AppError(.net, 6, messageKey: "error.net.music", detail: "bad search URL")
        }
        var request = URLRequest(url: url)
        request.setValue("GadgetCut/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await dataWithRetry(request)
        guard let http = response as? HTTPURLResponse else {
            throw AppError(.net, 6, messageKey: "error.net.music", detail: "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AppError(.net, 6, messageKey: "error.net.music", detail: "HTTP \(http.statusCode)")
        }
        do {
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            return Self.tracks(from: decoded)
        } catch {
            throw AppError(.net, 6, messageKey: "error.net.music", detail: "Invalid response")
        }
    }

    /// One retry for transient transport errors and 429/5xx so a brief Wi-Fi
    /// blip does not fail the whole search. Cancellation always wins.
    private func dataWithRetry(_ request: URLRequest) async throws -> (Data, URLResponse) {
        var attempt = 0
        while true {
            do {
                let result = try await session.data(for: request)
                if let http = result.1 as? HTTPURLResponse,
                   Self.isRetryableStatus(http.statusCode),
                   attempt == 0 {
                    attempt += 1
                    try await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                if let urlError = error as? URLError {
                    if urlError.code == .cancelled { throw CancellationError() }
                    if attempt == 0, Self.isTransient(urlError) {
                        attempt += 1
                        try await Task.sleep(nanoseconds: 400_000_000)
                        continue
                    }
                }
                throw Self.mapNetworkError(error, key: "error.net.music", number: 6, category: .net)
            }
        }
    }

    /// Maps the API payload to tracks. Separate from `search` so the mapping
    /// can be tested without the network.
    static func tracks(from response: Response) -> [Track] {
        response.results.compactMap { item in
            guard let streamURL = item.url, !streamURL.isEmpty else { return nil }
            return Track(
                id: item.id,
                title: item.title.isEmpty ? "Untitled" : item.title,
                creator: item.creator ?? "",
                license: item.license ?? "cc0",
                licenseVersion: item.licenseVersion ?? "",
                duration: Double(item.duration ?? 0) / 1000.0,
                provider: item.provider ?? "",
                streamURL: streamURL,
                landingURL: item.foreignLandingURL ?? ""
            )
        }
    }

    /// Downloads a track into the app's music cache and returns the local file.
    func download(_ track: Track) async throws -> URL {
        guard let url = URL(string: track.streamURL) else {
            throw AppError(.asset, 2, messageKey: "error.asset.music", detail: track.streamURL)
        }
        let (temporary, response) = try await downloadWithRetry(url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AppError(.asset, 2, messageKey: "error.asset.music", detail: "HTTP \(http.statusCode)")
        }
        let folder = try Self.musicFolder()
        let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
        let name = "\(StockMusicService.fileName(for: track.id)).\(ext)"
        let destination = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        Self.writeSidecar(Sidecar(
            title: track.title,
            creator: track.creator,
            license: track.licenseLabel,
            provider: track.provider
        ), for: destination)
        return destination
    }

    private func downloadWithRetry(_ url: URL) async throws -> (URL, URLResponse) {
        var attempt = 0
        while true {
            do {
                let result = try await session.download(from: url)
                if let http = result.1 as? HTTPURLResponse,
                   Self.isRetryableStatus(http.statusCode),
                   attempt == 0 {
                    attempt += 1
                    try await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                if let urlError = error as? URLError {
                    if urlError.code == .cancelled { throw CancellationError() }
                    if attempt == 0, Self.isTransient(urlError) {
                        attempt += 1
                        try await Task.sleep(nanoseconds: 400_000_000)
                        continue
                    }
                }
                throw Self.mapNetworkError(error, key: "error.asset.music", number: 2, category: .asset)
            }
        }
    }

    /// Creator and license for a downloaded track, stored next to the audio
    /// file so the credit survives restarts and can be reused as BGM.
    struct Sidecar: Codable, Equatable {
        var title: String
        var creator: String
        var license: String
        var provider: String
    }

    static func sidecarURL(for audioURL: URL) -> URL {
        audioURL.deletingPathExtension().appendingPathExtension("json")
    }

    static func sidecar(for audioURL: URL) -> Sidecar? {
        let url = sidecarURL(for: audioURL)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Sidecar.self, from: data)
    }

    static func writeSidecar(_ sidecar: Sidecar, for audioURL: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(sidecar) else { return }
        try? data.write(to: sidecarURL(for: audioURL), options: .atomic)
    }

    static func musicFolder() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let folder = base.appendingPathComponent("GadgetCut/music", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Stable file name for a track id.
    static func fileName(for id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = String(id.unicodeScalars.filter { allowed.contains($0) })
        return cleaned.isEmpty ? UUID().uuidString : cleaned
    }
}
