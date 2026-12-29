import XCTest
@testable import GadgetCut

/// The failure card must name what actually happened. A provider timeout was
/// previously reported as "the generated script was not valid JSON", blaming
/// output that never arrived.
@MainActor
final class ScriptServiceFailureTests: XCTestCase {
    func testTimeoutIsReportedAsTimeoutNotBrokenJSON() {
        let failure = ScriptService.networkFailure(URLError(.timedOut))
        XCTAssertEqual(failure?.code, "E-MAC-NET-0004")
        XCTAssertEqual(failure?.messageKey, "error.net.llmTimeout")
        XCTAssertEqual(failure?.detail, "")
    }

    func testConnectionFailureIsReportedAsOffline() {
        for code in [URLError.Code.cannotConnectToHost, .notConnectedToInternet, .networkConnectionLost] {
            let failure = ScriptService.networkFailure(URLError(code))
            XCTAssertEqual(failure?.code, "E-MAC-NET-0005", "\(code)")
        }
    }

    func testNonTransportFailureKeepsItsOwnMessage() {
        XCTAssertNil(ScriptService.networkFailure(URLError(.badURL)))
        XCTAssertNil(ScriptService.networkFailure(AppError.scriptInvalid))
        XCTAssertNil(ScriptService.networkFailure(CancellationError()))
    }

    func testDeterministicHTTPFailuresAreNotRetried() {
        func http(_ status: Int) -> AppError {
            AppError(.net, 1, messageKey: "error.net.llm", detail: "HTTP \(status): nope")
        }
        XCTAssertFalse(ScriptService.isRetryable(http(400)))
        XCTAssertFalse(ScriptService.isRetryable(http(401)))
        XCTAssertFalse(ScriptService.isRetryable(http(403)))
        XCTAssertFalse(ScriptService.isRetryable(http(404)))
        XCTAssertTrue(ScriptService.isRetryable(http(408)))
        XCTAssertTrue(ScriptService.isRetryable(http(429)))
        XCTAssertTrue(ScriptService.isRetryable(http(500)))
        XCTAssertTrue(ScriptService.isRetryable(URLError(.timedOut)))
        XCTAssertTrue(ScriptService.isRetryable(AppError(.net, 2, messageKey: "error.net.script", detail: "bad json")))
    }
}
