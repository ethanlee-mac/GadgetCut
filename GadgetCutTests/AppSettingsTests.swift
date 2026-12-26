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

    func testLegacyPayloadDefaultsToQwenWithItsMeasuredSampling() throws {
        let json = """
        {"ttsModelPath":"/tmp/model","ttsSpeed":1.0}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        XCTAssertEqual(settings.ttsEngine, .qwen)
        XCTAssertEqual(settings.qwenLanguage, "app")
        XCTAssertEqual(settings.qwenTemperature, 0.70, accuracy: 0.001)
        XCTAssertEqual(settings.qwenTopP, 0.90, accuracy: 0.001)
        XCTAssertEqual(settings.qwenRepetitionPenalty, 1.5, accuracy: 0.001)
    }

    /// Settings saved while the removed VoxCPM2 engine was selected must fall
    /// back to Qwen instead of failing the decode and resetting every setting.
    func testLegacyVoxEnginePayloadFallsBackToQwen() throws {
        let json = """
        {"ttsEngine":"voxcpm2","ttsVoxModelPath":"/tmp/vox","voxInferenceSteps":16,"qwenTopK":40,"llmModel":"glm-test"}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        XCTAssertEqual(settings.ttsEngine, .qwen)
        XCTAssertEqual(settings.qwenTopK, 40)
        XCTAssertEqual(settings.llmModel, "glm-test")
    }

    func testEngineOptionsRoundTrip() throws {
        var original = AppSettings()
        original.ttsEngine = .qwen
        original.qwenTopK = 40
        original.qwenTemperature = 0.85

        let decoded = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(original)
        )

        XCTAssertEqual(decoded, original)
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

    /// Intro/outro files live per ratio, so one slot must never leak into the
    /// other three when the user only changes one.
    func testIntroOutroPathsAreIndependentPerAspect() {
        var settings = AppSettings()
        settings.setIntroOutroPath("/tmp/169-intro.mov", for: .landscape, isIntro: true)
        settings.setIntroOutroPath("/tmp/916-outro.mov", for: .portrait, isIntro: false)

        XCTAssertEqual(settings.introOutroPath(for: .landscape, isIntro: true), "/tmp/169-intro.mov")
        XCTAssertEqual(settings.introOutroPath(for: .portrait, isIntro: false), "/tmp/916-outro.mov")
        XCTAssertEqual(settings.introOutroPath(for: .landscape, isIntro: false), "")
        XCTAssertEqual(settings.introOutroPath(for: .portrait, isIntro: true), "")

        settings.setIntroOutroPath("", for: .landscape, isIntro: true)
        XCTAssertEqual(settings.introOutroPath(for: .landscape, isIntro: true), "")
        XCTAssertEqual(settings.introOutroPath(for: .portrait, isIntro: false), "/tmp/916-outro.mov")
    }

    func testCorruptSettingsPayloadIsKeptBeforeFallingBackToDefaults() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: AppSettings.defaultsKey)
        let originalBackup = defaults.object(forKey: AppSettings.corruptBackupKey)
        defer {
            if let original { defaults.set(original, forKey: AppSettings.defaultsKey) }
            else { defaults.removeObject(forKey: AppSettings.defaultsKey) }
            if let originalBackup { defaults.set(originalBackup, forKey: AppSettings.corruptBackupKey) }
            else { defaults.removeObject(forKey: AppSettings.corruptBackupKey) }
        }
        let corrupt = Data("not-json".utf8)
        defaults.set(corrupt, forKey: AppSettings.defaultsKey)
        defaults.removeObject(forKey: AppSettings.corruptBackupKey)

        let settings = AppSettings.load()

        XCTAssertEqual(settings.llmModel, AppSettings().llmModel)
        XCTAssertEqual(defaults.data(forKey: AppSettings.corruptBackupKey), corrupt)
    }

    func testLegacyPayloadHasNoIntroOutroDefaults() throws {
        let json = """
        {"language":"ko"}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        for aspect in Aspect.allCases {
            XCTAssertEqual(settings.introOutroPath(for: aspect, isIntro: true), "")
            XCTAssertEqual(settings.introOutroPath(for: aspect, isIntro: false), "")
        }
    }
}