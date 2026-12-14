import AppKit
import Network
import XCTest
@testable import GadgetCut

/// Loopback HTTP server used by the download tests. One response per
/// connection (no keep-alive), which is all a product-image or clip fetch
/// needs. It exists so the download path is exercised against a real socket —
/// status codes, retries, byte counts — instead of a mock of `URLSession`.
final class LoopbackHTTPServer {
    struct Response {
        var status: Int
        var body: Data
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "GadgetCutTests.LoopbackHTTPServer")
    private let lock = NSLock()
    /// Receives the request index (0 for the first request) and the path, so a
    /// test can answer "fail once, then succeed".
    private let handler: (Int, String) -> Response
    private var requests: [String] = []

    private(set) var port: UInt16 = 0

    init(handler: @escaping (Int, String) -> Response) throws {
        self.handler = handler
        listener = try NWListener(using: .tcp, on: .any)
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests.count
    }

    var requestedPaths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    func start() throws {
        let ready = XCTestExpectation(description: "loopback listener ready")
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.port = self.listener.port?.rawValue ?? 0
                ready.fulfill()
            case .failed(let error):
                XCTFail("listener failed: \(error)")
                ready.fulfill()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        guard XCTWaiter.wait(for: [ready], timeout: 5) == .completed, port > 0 else {
            throw XCTSkip("loopback listener did not start")
        }
    }

    func stop() {
        listener.cancel()
    }

    func url(path: String) -> String {
        "http://127.0.0.1:\(port)\(path)"
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                self.lock.lock()
                let index = self.requests.count
                self.requests.append(path)
                self.lock.unlock()
                self.respond(self.handler(index, path), on: connection)
            } else if error != nil || isComplete {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func respond(_ response: Response, on connection: NWConnection) {
        let reason = response.status == 200 ? "OK" : "Server Error"
        var head = "HTTP/1.1 \(response.status) \(reason)\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(response.body)
        connection.send(
            content: payload,
            completion: .contentProcessed { _ in connection.cancel() }
        )
    }
}

/// A 5 GB product clip used to arrive as "failed" after a 120 s resource
/// timeout, and the download path had no test that touched a socket at all.
/// These tests pin the behaviour the import panel promises: bytes land on
/// disk, transient server errors are retried, and a hard error is reported as
/// one failed item instead of a silent retry loop.
@MainActor
final class MediaDownloadNetworkTests: XCTestCase {
    private var servers: [LoopbackHTTPServer] = []
    private var cacheURLs: [URL] = []

    override func tearDown() {
        servers.forEach { $0.stop() }
        servers = []
        cacheURLs.forEach { try? FileManager.default.removeItem(at: $0) }
        cacheURLs = []
        super.tearDown()
    }

    private func server(_ handler: @escaping (Int, String) -> LoopbackHTTPServer.Response) throws -> LoopbackHTTPServer {
        let server = try LoopbackHTTPServer(handler: handler)
        try server.start()
        servers.append(server)
        return server
    }

    private func body(bytes: Int) -> Data {
        var data = Data(count: bytes)
        for index in 0..<bytes { data[index] = UInt8(index % 251) }
        return data
    }

    /// A real PNG, because images go through `MediaProbe`: garbage bytes
    /// would be marked failed before the cache could be checked.
    private func pngData(side: Int = 8) throws -> Data {
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).fill()
        image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func asset(path: String, server: LoopbackHTTPServer, kind: MediaKind = .video) -> MediaAsset {
        MediaAsset(remoteURL: server.url(path: path), kind: kind)
    }

    private func track(_ asset: MediaAsset) {
        if let path = asset.localPath { cacheURLs.append(URL(fileURLWithPath: path)) }
    }

    func testResolveWritesRealBytesAndCountsTheFile() async throws {
        let payload = body(bytes: 240_000)
        let server = try server { _, _ in .init(status: 200, body: payload) }
        let library = MediaLibrary()
        let target = asset(path: "/clip.mp4", server: server)
        let batch = library.beginBatch(plan: library.downloadPlan(for: [target]))
        XCTAssertNotNil(batch)

        let resolved = await library.resolve(target)
        track(resolved)
        if let batch { library.endBatch(batch) }

        XCTAssertEqual(resolved.status, .ready)
        let url = try XCTUnwrap(resolved.fileURL)
        XCTAssertEqual(try Data(contentsOf: url).count, payload.count)
        XCTAssertNil(library.progress[target.id], "finished downloads must not leave a stale bar")
        XCTAssertEqual(server.requestCount, 1)
    }

    func testSecondResolveReusesTheCacheInsteadOfDownloadingAgain() async throws {
        let payload = try pngData()
        let server = try server { _, _ in .init(status: 200, body: payload) }
        let library = MediaLibrary()
        let first = asset(path: "/reuse.png", server: server, kind: .image)
        let firstResult = await library.resolve(first)
        track(firstResult)

        // A fresh import of the same URL carries no localPath, like a source
        // restart: the cache hash has to catch it without a second request.
        let second = asset(path: "/reuse.png", server: server, kind: .image)
        let secondResult = await library.resolve(second)
        track(secondResult)

        XCTAssertEqual(firstResult.status, .ready)
        XCTAssertEqual(secondResult.status, .ready)
        XCTAssertEqual(server.requestCount, 1, "a cached file must not be fetched twice")
    }

    func testTransientServerErrorIsRetried() async throws {
        let payload = body(bytes: 120_000)
        let server = try server { index, _ in
            index == 0 ? .init(status: 500, body: Data()) : .init(status: 200, body: payload)
        }
        let library = MediaLibrary()
        let target = asset(path: "/retry.mp4", server: server)

        let resolved = await library.resolve(target)
        track(resolved)

        XCTAssertEqual(resolved.status, .ready)
        XCTAssertEqual(server.requestCount, 2)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(resolved.fileURL)).count, payload.count)
    }

    func testHardErrorFailsOnceAndCountsTheItem() async throws {
        let server = try server { _, _ in .init(status: 404, body: Data()) }
        let library = MediaLibrary()
        let target = asset(path: "/missing.mp4", server: server)

        let resolved = await library.resolve(target)

        XCTAssertEqual(resolved.status, .failed)
        XCTAssertNil(resolved.localPath)
        XCTAssertEqual(server.requestCount, 1, "404 is permanent, so it must not retry")
    }

    func testFailedItemAdvancesTheBatchCounters() async throws {
        let server = try server { _, _ in .init(status: 404, body: Data()) }
        let library = MediaLibrary()
        let target = asset(path: "/missing.mp4", server: server)
        XCTAssertNotNil(library.beginBatch(plan: library.downloadPlan(for: [target])))

        _ = await library.resolve(target)

        let stats = try XCTUnwrap(library.downloadStats)
        XCTAssertEqual(stats.failed, 1)
        XCTAssertEqual(stats.finished, 1)
        XCTAssertEqual(stats.remaining, 0)
        XCTAssertFalse(stats.isActive)
        XCTAssertEqual(stats.fraction, 1, accuracy: 0.0001)
    }

    // MARK: URL candidates

    func testAliExpressCandidateOrderIsOriginalThenH264ThenPlain() {
        let remote = "https://video.aliexpress-media.com/play/u/ae_sg_item/3012244151/p/1/e/6/t/10301/5000246864613.mp4?from=safari&definition=h265"
        let candidates = MediaLibrary.downloadCandidates(for: remote)

        XCTAssertEqual(candidates.count, 3)
        XCTAssertEqual(candidates.first, remote, "the original rendition is tried first")
        XCTAssertTrue(candidates[1].contains("definition=h264"), "h265 is the rendition that stalls")
        XCTAssertEqual(
            candidates[2],
            "https://video.aliexpress-media.com/play/u/ae_sg_item/3012244151/p/1/e/6/t/10301/5000246864613.mp4?from=safari",
            "the last resort drops the definition parameter entirely"
        )
    }

    func testPlainURLsHaveASingleCandidate() {
        let remote = "https://ae01.alicdn.com/kf/S1a2b3c4d.jpg"
        XCTAssertEqual(MediaLibrary.downloadCandidates(for: remote), [remote])
        // A non-AliExpress host keeps its query string untouched.
        let other = "https://cdn.example.com/clip.mp4?definition=h265"
        XCTAssertEqual(MediaLibrary.downloadCandidates(for: other), [other])
    }
}
