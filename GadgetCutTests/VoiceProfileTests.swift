import AVFoundation
import XCTest
@testable import GadgetCut

final class VoiceProfileTests: XCTestCase {
    private var root: URL!
    private let manager = FileManager.default

    override func setUpWithError() throws {
        root = manager.temporaryDirectory
            .appendingPathComponent("GadgetCutVoiceProfileTests-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? manager.removeItem(at: root)
    }

    // MARK: Migration

    func testLegacyReferenceBecomesDefaultProfileOnce() throws {
        let audio = try makeFile("legacy/ref.wav")
        let text = try makeFile("legacy/ref.txt")
        let json = """
        {
          "voiceRefPath": "\(audio.path)",
          "voiceRefTextPath": "\(text.path)",
          "voiceRefSource": "imported",
          "voiceRefSourceName": "my-sample.wav",
          "ttsSpeed": 1.05
        }
        """.data(using: .utf8)!

        let settings = try JSONDecoder().decode(AppSettings.self, from: json)

        XCTAssertEqual(settings.voiceProfiles.count, 1)
        let profile = try XCTUnwrap(settings.voiceProfiles.first)
        XCTAssertEqual(profile.id, VoiceProfile.legacyReferenceID)
        XCTAssertEqual(settings.activeVoiceProfileID, profile.id)
        XCTAssertEqual(profile.refAudioPath, audio.path)
        XCTAssertEqual(profile.refTextPath, text.path)
        XCTAssertEqual(profile.source, VoiceReferenceSource.imported.rawValue)
        XCTAssertEqual(profile.sourceName, "my-sample.wav")
        XCTAssertTrue(profile.isFallback)
        XCTAssertFalse(profile.name.isEmpty)
        XCTAssertTrue(settings.voiceProfilesMigrated)

        // A second decode must not duplicate or re-adopt the legacy reference.
        let decodedAgain = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(settings)
        )
        XCTAssertEqual(decodedAgain.voiceProfiles.count, 1)
        XCTAssertEqual(decodedAgain.activeVoiceProfileID, profile.id)
    }

    func testNewSettingsDoNotRunLegacyAdoption() throws {
        // A fresh install must not scan the user's real Application Support
        // folder just because settings were encoded and decoded again.
        let decoded = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(AppSettings())
        )

        XCTAssertTrue(decoded.voiceProfiles.isEmpty)
        XCTAssertTrue(decoded.voiceProfilesMigrated)
    }

    func testDeletedLegacyProfileIsNotResurrected() throws {
        let audio = try makeFile("legacy/ref.wav")
        var settings = AppSettings()
        settings.voiceProfilesMigrated = false
        settings.voiceRefPath = audio.path
        settings.voiceRefTextPath = audio.path
        settings.reconcileVoiceProfiles()
        XCTAssertEqual(settings.voiceProfiles.count, 1)

        settings.voiceProfiles = []
        settings.activeVoiceProfileID = nil
        settings.reconcileVoiceProfiles()

        XCTAssertTrue(settings.voiceProfiles.isEmpty)
        XCTAssertNil(settings.activeVoiceProfileID)
    }

    func testReconcileMovesDanglingActiveIDToFirstProfile() {
        var settings = AppSettings()
        let first = makeProfile(name: "A")
        let second = makeProfile(name: "B")
        settings.voiceProfiles = [first, second]
        settings.activeVoiceProfileID = UUID()

        settings.reconcileVoiceProfiles()

        XCTAssertEqual(settings.activeVoiceProfileID, first.id)
    }

    // MARK: Selection

    func testVoiceProfileResolutionFallsBackToActive() {
        var settings = AppSettings()
        let first = makeProfile(name: "A")
        let second = makeProfile(name: "B")
        settings.voiceProfiles = [first, second]
        settings.activeVoiceProfileID = second.id

        XCTAssertEqual(settings.voiceProfile(id: nil)?.id, second.id)
        XCTAssertEqual(settings.voiceProfile(id: first.id)?.id, first.id)
        XCTAssertEqual(settings.voiceProfile(id: UUID())?.id, second.id)
        XCTAssertEqual(settings.activeVoiceProfile?.id, second.id)
    }

    func testConfigurationUsesSelectedProfilePathsAndSpeed() throws {
        var settings = AppSettings()
        let audio = try makeFile("profile-a/ref.wav")
        let text = try makeFile("profile-a/ref.txt")
        let profile = makeProfile(name: "A", audio: audio, text: text)
        settings.voiceProfiles = [profile]
        settings.activeVoiceProfileID = profile.id
        settings.ttsSpeed = 1.15

        let configuration = TTSService.configuration(
            settings: settings,
            language: .ko,
            voiceProfileID: profile.id
        )

        XCTAssertEqual(configuration.refAudioPath, audio.path)
        XCTAssertEqual(configuration.refTextPath, text.path)
        XCTAssertEqual(configuration.speed, 1.15, accuracy: 0.001)
        XCTAssertEqual(configuration.language, "Korean")
    }

    // MARK: Cache key

    func testCacheKeyChangesWhenReferenceChanges() throws {
        let first = try makeFile("voice-a/ref.wav", contents: Data(repeating: 1, count: 32))
        let second = try makeFile("voice-b/ref.wav", contents: Data(repeating: 2, count: 32))
        let text = try makeFile("voice/ref.txt")

        let base = configuration(refAudio: first, refText: text)
        let other = configuration(refAudio: second, refText: text)
        let service = TTSService()

        let firstKey = service.cacheKey(text: "안녕하세요", configuration: base)
        XCTAssertNotEqual(firstKey, service.cacheKey(text: "안녕하세요", configuration: other))
        XCTAssertEqual(firstKey, service.cacheKey(text: "안녕하세요", configuration: base))
    }

    // MARK: Transcript readiness

    func testReferenceTextTreatsBlankFileAsMissing() throws {
        let blank = try makeFile("blank/ref.txt", contents: Data(" \n".utf8))
        XCTAssertNil(TTSService.referenceText(at: blank.path))

        let filled = try makeFile("filled/ref.txt", contents: Data("안녕하세요".utf8))
        XCTAssertEqual(TTSService.referenceText(at: filled.path), "안녕하세요")
        XCTAssertNil(TTSService.referenceText(at: root.appendingPathComponent("missing/ref.txt").path))
    }

    func testSetupReportRejectsBlankTranscript() throws {
        let audio = try makeFile("setup/ref.wav")
        let text = try makeFile("setup/ref.txt", contents: Data("\n  \n".utf8))

        let report = TTSService().setupReport(
            configuration: configuration(refAudio: audio, refText: text)
        )

        XCTAssertTrue(report.refAudioExists)
        XCTAssertFalse(report.refTextExists)
        XCTAssertTrue(report.refTextRequired)
        XCTAssertFalse(report.isReady)
    }

    // MARK: Names

    func testDisplayNameKeepsShortPrefixAndDropsDescription() {
        XCTAssertEqual(
            VoiceProfileStore.displayName(
                for: URL(fileURLWithPath: "/tmp/남1 - 멘사가 초등 덧셈에 진땀 (보컬).wav")
            ),
            "남1"
        )
        XCTAssertEqual(
            VoiceProfileStore.displayName(
                for: URL(fileURLWithPath: "/tmp/여2 (보컬).wav")
            ),
            "여2"
        )
        XCTAssertEqual(
            VoiceProfileStore.displayName(
                for: URL(fileURLWithPath: "/tmp/plain-sample.wav")
            ),
            "plain-sample"
        )
    }

    func testUniqueNameAddsNumberSuffixCaseInsensitively() {
        XCTAssertEqual(VoiceProfileStore.uniqueName("남1", existing: ["남1 2"]), "남1")
        XCTAssertEqual(VoiceProfileStore.uniqueName("남1", existing: ["남1"]), "남1 2")
        XCTAssertEqual(VoiceProfileStore.uniqueName("남1", existing: ["남1", "남1 2"]), "남1 3")
        XCTAssertEqual(VoiceProfileStore.uniqueName("  ", existing: []), "Voice")
    }

    // MARK: Import trimming

    func testImportSampleTrimsLongAudioToTwentySeconds() throws {
        let source = root.appendingPathComponent("long.wav")
        try writeSine(to: source, seconds: 22, sampleRate: 48_000)
        let audio = root.appendingPathComponent("out/ref.wav")
        let text = root.appendingPathComponent("out/ref.txt")

        let duration = try VoiceReferenceImporter.importSample(
            from: source,
            audioDestination: audio,
            textDestination: text,
            script: "",
            trimTo: 20
        )

        XCTAssertEqual(duration, 20, accuracy: 0.15)
        XCTAssertTrue(manager.fileExists(atPath: audio.path))
        XCTAssertTrue(manager.fileExists(atPath: text.path))
        XCTAssertFalse(
            try manager.contentsOfDirectory(atPath: audio.deletingLastPathComponent().path)
                .contains { $0.hasPrefix(".import-") }
        )
    }

    // MARK: Delete

    /// A profile added but never recorded has no folder yet. Deleting it must
    /// still succeed, otherwise the row could never be removed.
    func testDeleteOfUnrecordedProfileSucceeds() throws {
        let profile = VoiceProfileStore.makeProfile(name: "미녹음", source: .recorded)
        XCTAssertFalse(manager.fileExists(atPath: profile.refAudioURL.path))
        XCTAssertNoThrow(try VoiceProfileStore.delete(profile))
    }

    /// The legacy pair lives outside `tts/voices`; the app references it in
    /// place and must never delete it.
    func testDeleteLeavesLegacyReferenceFiles() throws {
        let audio = try makeFile("legacy/ref.wav")
        let text = try makeFile("legacy/ref.txt")
        let profile = makeProfile(name: "기본", audio: audio, text: text)
        try VoiceProfileStore.delete(profile)
        XCTAssertTrue(manager.fileExists(atPath: audio.path))
        XCTAssertTrue(manager.fileExists(atPath: text.path))
    }

    // MARK: Fixtures

    private func makeProfile(name: String, audio: URL? = nil, text: URL? = nil) -> VoiceProfile {
        VoiceProfile(
            name: name,
            refAudioPath: audio?.path ?? root.appendingPathComponent("ref.wav").path,
            refTextPath: text?.path ?? root.appendingPathComponent("ref.txt").path
        )
    }

    private func configuration(refAudio: URL, refText: URL) -> TTSService.Configuration {
        TTSService.Configuration(
            modelPath: "",
            venvPath: "",
            refAudioPath: refAudio.path,
            refTextPath: refText.path,
            language: "Korean",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
    }

    private func makeFile(_ relativePath: String, contents: Data = Data("sample".utf8)) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try manager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: url)
        return url
    }

    private func writeSine(to url: URL, seconds: Double, sampleRate: Double) throws {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ) else {
            return XCTFail("cannot create format")
        }
        let frames = AVAudioFrameCount(seconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return XCTFail("cannot create buffer")
        }
        buffer.frameLength = frames
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<Int(frames) {
            samples[frame] = sin(2 * .pi * 440 * Float(frame) / Float(sampleRate)) * 0.2
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }
}
