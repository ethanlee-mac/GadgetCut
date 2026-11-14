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
        XCTAssertTrue(settings.llmAvailableModels.isEmpty)
        XCTAssertEqual(settings.pronunciationEntries, PronunciationDictionary.defaults)
    }

    func testLegacyPronunciationDefaultMigratesOnce() throws {
        let oldEntries = """
        [{"source":"가젯컷","spoken":"가제트컷","example":"가젯컷"}]
        """
        let json = """
        {"pronunciationEntries":\(oldEntries)}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        XCTAssertEqual(settings.pronunciationEntries.first?.spoken, "가제트 컷")
        XCTAssertEqual(settings.pronunciationDefaultsVersion, PronunciationDictionary.currentDefaultsVersion)
    }

    func testCustomizedOldReadingSurvivesAfterVersionTwo() throws {
        var original = AppSettings()
        original.pronunciationEntries = [
            PronunciationEntry(source: "가젯컷", spoken: "가제트컷")
        ]
        let decoded = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(original)
        )

        XCTAssertEqual(decoded.pronunciationEntries.first?.spoken, "가제트컷")
    }

    func testRoundTripPreservesPronunciationAndModelList() throws {
        var original = AppSettings()
        original.llmAvailableModels = ["big-pickle", "glm-5.3-flash-free"]
        original.pronunciationEntries = [
            PronunciationEntry(source: "ZEN", spoken: "젠", example: "ZEN 프록시")
        ]

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)

        XCTAssertEqual(decoded.llmAvailableModels, original.llmAvailableModels)
        XCTAssertEqual(decoded.pronunciationEntries, original.pronunciationEntries)
        XCTAssertEqual(decoded, original)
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