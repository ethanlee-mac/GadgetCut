import XCTest
@testable import GadgetCut

/// Lifecycle regressions for the line-oriented TTS daemon client: stopping
/// must release a pending request instead of hanging, and a failed launch must
/// leave the client reusable.
final class TTSClientTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutTTSClient-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A daemon stand-in that accepts requests and never answers them.
    private func makeIdleDaemonScript() throws -> URL {
        let url = directory.appendingPathComponent("idle-daemon.sh")
        let script = """
        #!/bin/sh
        while IFS= read -r line; do
          :
        done
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    func testStopFailsPendingSynthesize() async throws {
        let script = try makeIdleDaemonScript()
        let client = TTSClient()
        try await client.start(python: script.path, script: "")
        let running = await client.isRunning
        XCTAssertTrue(running)

        let request = Task {
            try await client.synthesize(
                text: "hello",
                engine: .qwen,
                model: "test-model",
                out: self.directory.appendingPathComponent("out.wav"),
                language: "English",
                refAudio: nil,
                refText: nil,
                timeout: 30
            )
        }
        // Let the request reach the continuation before stopping the client.
        try await Task.sleep(nanoseconds: 200_000_000)
        await client.stop()

        do {
            _ = try await request.value
            XCTFail("pending synthesize should fail when the client stops")
        } catch {
            XCTAssertTrue(error is TTSClient.ClientError)
        }
        let stillRunning = await client.isRunning
        XCTAssertFalse(stillRunning)
    }

    func testFailedStartCleansUpAndAllowsRetry() async throws {
        let client = TTSClient()
        do {
            try await client.start(
                python: directory.appendingPathComponent("missing-python").path,
                script: ""
            )
            XCTFail("start should fail for a missing executable")
        } catch {
            XCTAssertTrue(error is TTSClient.ClientError)
        }
        let runningAfterFailure = await client.isRunning
        XCTAssertFalse(runningAfterFailure)

        let script = try makeIdleDaemonScript()
        try await client.start(python: script.path, script: "")
        let runningAfterRetry = await client.isRunning
        XCTAssertTrue(runningAfterRetry)
        await client.stop()
    }

    /// When the daemon dies between requests the next call must fail fast
    /// instead of waiting for the full timeout, and a fresh start must work.
    func testSynthesizeFailsFastAfterDaemonExitAndCanRestart() async throws {
        let script = directory.appendingPathComponent("crash-daemon.sh")
        let body = """
        #!/bin/sh
        IFS= read -r line
        exit 7
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let client = TTSClient()
        try await client.start(python: script.path, script: "")
        do {
            _ = try await client.synthesize(
                text: "hello",
                engine: .qwen,
                model: "test-model",
                out: directory.appendingPathComponent("out.wav"),
                language: "English",
                refAudio: nil,
                refText: nil,
                timeout: 5
            )
            XCTFail("a crashing daemon should fail the request")
        } catch {
            XCTAssertTrue(error is TTSClient.ClientError)
        }
        let runningAfterExit = await client.isRunning
        XCTAssertFalse(runningAfterExit)

        let idle = try makeIdleDaemonScript()
        try await client.start(python: idle.path, script: "")
        let restarted = await client.isRunning
        XCTAssertTrue(restarted)
        await client.stop()
    }

    func testSynthesizeWithoutStartThrowsTerminated() async {
        let client = TTSClient()
        do {
            _ = try await client.synthesize(
                text: "hello",
                engine: .qwen,
                model: "test-model",
                out: directory.appendingPathComponent("out.wav"),
                language: "English",
                refAudio: nil,
                refText: nil,
                timeout: 1
            )
            XCTFail("synthesize without a running daemon should throw")
        } catch {
            XCTAssertTrue(error is TTSClient.ClientError)
        }
    }
}
