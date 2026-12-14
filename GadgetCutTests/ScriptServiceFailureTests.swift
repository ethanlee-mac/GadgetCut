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
}
