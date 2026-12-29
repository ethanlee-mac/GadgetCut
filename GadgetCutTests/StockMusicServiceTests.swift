import XCTest
@testable import GadgetCut

/// The music catalog talks to the Openverse API. Only the mapping and the
/// license handling are covered here; the network call itself is verified in
/// the running app.
final class StockMusicServiceTests: XCTestCase {
    private let payload = """
    {
      "result_count": 2,
      "results": [
        {
          "id": "abc-123",
          "title": "Upbeat loop",
          "creator": "mistermender",
          "license": "cc0",
          "license_version": "1.0",
          "duration": 57640,
          "provider": "freesound",
          "url": "https://cdn.freesound.org/previews/512/512340_5332360-hq.mp3",
          "foreign_landing_url": "https://freesound.org/people/mistermender/sounds/1/"
        },
        {
          "id": "def-456",
          "title": "",
          "creator": null,
          "license": "pdm",
          "duration": null,
          "provider": "wikimedia",
          "url": "https://upload.wikimedia.org/clip.wav"
        },
        {
          "id": "no-url",
          "title": "Broken entry",
          "url": null
        }
      ]
    }
    """

    func testMapsApiPayloadToTracks() throws {
        let decoded = try JSONDecoder().decode(StockMusicService.Response.self, from: Data(payload.utf8))
        let tracks = StockMusicService.tracks(from: decoded)

        XCTAssertEqual(tracks.count, 2, "entries without an audio file are dropped")
        XCTAssertEqual(tracks[0].id, "abc-123")
        XCTAssertEqual(tracks[0].title, "Upbeat loop")
        XCTAssertEqual(tracks[0].creator, "mistermender")
        XCTAssertEqual(tracks[0].licenseLabel, "CC0 1.0")
        XCTAssertEqual(tracks[0].duration, 57.64, accuracy: 0.01)
        XCTAssertEqual(tracks[0].durationLabel, "0:58")
        XCTAssertEqual(tracks[0].provider, "freesound")
        XCTAssertFalse(tracks[0].landingURL.isEmpty)
    }

    func testFillsMissingFieldsWithSafeDefaults() throws {
        let decoded = try JSONDecoder().decode(StockMusicService.Response.self, from: Data(payload.utf8))
        let tracks = StockMusicService.tracks(from: decoded)

        XCTAssertEqual(tracks[1].title, "Untitled")
        XCTAssertEqual(tracks[1].creator, "")
        XCTAssertEqual(tracks[1].duration, 0)
        XCTAssertEqual(tracks[1].durationLabel, "0:00")
    }

    func testDefaultLicensesOnlyAllowPublicDomain() {
        XCTAssertEqual(StockMusicService.defaultLicenses, "cc0,pdm")
        XCTAssertFalse(StockMusicService.defaultLicenses.contains("by-nc"))
    }

    func testFileNameIsSafeForTheFileSystem() {
        XCTAssertEqual(StockMusicService.fileName(for: "abc-123"), "abc-123")
        XCTAssertEqual(StockMusicService.fileName(for: "a/b:c*d"), "abcd")
    }

    func testMusicFolderIsInsideApplicationSupport() throws {
        let folder = try StockMusicService.musicFolder()
        XCTAssertTrue(folder.path.contains("GadgetCut/music"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: Network resilience

    private func makeStubbedSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MusicStubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    func testSearchRetriesOnceAfterTransientFailure() async throws {
        let lock = NSLock()
        var calls = 0
        MusicStubURLProtocol.handler = { _ in
            lock.lock()
            calls += 1
            let attempt = calls
            lock.unlock()
            if attempt == 1 {
                return .failure(URLError(.networkConnectionLost))
            }
            let body = Data(self.payload.utf8)
            let response = HTTPURLResponse(
                url: URL(string: "https://api.openverse.org/v1/audio/")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return .success((response, body))
        }
        defer { MusicStubURLProtocol.handler = nil }

        let service = StockMusicService(session: makeStubbedSession())
        let tracks = try await service.search(query: "loop")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(tracks.count, 2)
    }

    func testSearchRetriesServerErrorThenFailsWithMusicError() async throws {
        let lock = NSLock()
        var calls = 0
        MusicStubURLProtocol.handler = { request in
            lock.lock()
            calls += 1
            lock.unlock()
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 503,
                httpVersion: nil,
                headerFields: nil
            )!
            return .success((response, Data()))
        }
        defer { MusicStubURLProtocol.handler = nil }

        let service = StockMusicService(session: makeStubbedSession())
        do {
            _ = try await service.search(query: "loop")
            XCTFail("expected search failure")
        } catch let error as AppError {
            XCTAssertEqual(error.messageKey, "error.net.music")
            XCTAssertEqual(calls, 2)
        }
    }

    func testSearchDoesNotRetryCancellation() async throws {
        let lock = NSLock()
        var calls = 0
        MusicStubURLProtocol.handler = { _ in
            lock.lock()
            calls += 1
            lock.unlock()
            return .failure(URLError(.cancelled))
        }
        defer { MusicStubURLProtocol.handler = nil }

        let service = StockMusicService(session: makeStubbedSession())
        do {
            _ = try await service.search(query: "loop")
            XCTFail("expected cancellation")
        } catch is CancellationError {
            XCTAssertEqual(calls, 1)
        }
    }
}

private final class MusicStubURLProtocol: URLProtocol {
    enum Outcome {
        case success((HTTPURLResponse, Data))
        case failure(Error)
    }

    static var handler: ((URLRequest) -> Outcome)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        switch handler(request) {
        case .success(let (response, data)):
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
