import XCTest
@testable import GadgetCut

final class AppSettingsTests: XCTestCase {
    /// Settings written before T-034 have no exportSRT/description/thumbnail
    /// keys. Decoding must keep those defaults instead of resetting every
    /// stored preference.
    func testLegacyPayloadKeepsDefaultsForNewFields() throws {
        let json = """
        {"language":"ko","llmModel":"glm-test","outputFolder":"/tmp/gadgetcut","exportSRT":false}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        XCTAssertEqual(settings.language, .ko)
        XCTAssertEqual(settings.llmModel, "glm-test")
        XCTAssertEqual(settings.outputFolder, "/tmp/gadgetcut")
        XCTAssertFalse(settings.exportSRT)
        XCTAssertTrue(settings.exportDescription)
        XCTAssertTrue(settings.exportThumbnail)
    }

    func testRoundTripPreservesExportExtras() throws {
        var original = AppSettings()
        original.exportSRT = false
        original.exportDescription = true
        original.exportThumbnail = false

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)

        XCTAssertEqual(decoded, original)
    }
}