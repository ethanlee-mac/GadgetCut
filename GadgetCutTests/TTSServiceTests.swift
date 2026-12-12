import AVFoundation
import XCTest
@testable import GadgetCut

final class TTSServiceTests: XCTestCase {
    private var root: URL!
    private let manager = FileManager.default

    override func setUpWithError() throws {
        root = manager.temporaryDirectory
            .appendingPathComponent("GadgetCutTTSTests-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? manager.removeItem(at: root)
    }

    func testSetupReportIsReadyWithCompleteModelVenvAndReference() throws {
        let model = try makeModel(complete: true)
        let venv = try makeVenv(executable: true)
        let refAudio = try makeFile("ref.wav")
        let refText = try makeFile("ref.txt")

        let report = TTSService().setupReport(
            configuration: configuration(model: model, venv: venv, refAudio: refAudio, refText: refText)
        )

        XCTAssertEqual(report.resolvedModelPath, model.path)
        XCTAssertEqual(report.pythonPath, venv.appendingPathComponent("bin/python").path)
        XCTAssertTrue(report.refAudioExists)
        XCTAssertTrue(report.refTextExists)
        XCTAssertFalse(report.usesFallbackModel)
        XCTAssertTrue(report.isReady)
        XCTAssertTrue(report.missingKeys.isEmpty)
    }

    func testSetupReportFlagsMissingReferenceTextWithoutLosingModel() throws {
        let model = try makeModel(complete: true)
        let venv = try makeVenv(executable: true)
        let refAudio = try makeFile("ref.wav")

        let report = TTSService().setupReport(
            configuration: configuration(
                model: model,
                venv: venv,
                refAudio: refAudio,
                refText: root.appendingPathComponent("missing.txt")
            )
        )

        XCTAssertEqual(report.resolvedModelPath, model.path)
        XCTAssertFalse(report.refTextExists)
        XCTAssertFalse(report.isReady)
        XCTAssertEqual(report.missingKeys, ["refText"])
    }

    func testSetupReportTreatsNonExecutablePythonAsMissing() throws {
        let model = try makeModel(complete: true)
        let venv = try makeVenv(executable: false)
        let refAudio = try makeFile("ref.wav")
        let refText = try makeFile("ref.txt")

        let report = TTSService().setupReport(
            configuration: configuration(model: model, venv: venv, refAudio: refAudio, refText: refText)
        )

        XCTAssertNil(report.pythonPath)
        XCTAssertFalse(report.isReady)
        XCTAssertTrue(report.missingKeys.contains("venv"))
    }

    // MARK: Engines

    func testVoxModelIsDetectedByArchitectureWithoutSpeechTokenizer() throws {
        let model = try makeVoxModel()
        let venv = try makeVenv(executable: true)
        let report = TTSService().setupReport(
            configuration: configuration(
                model: root.appendingPathComponent("unused"),
                voxModel: model,
                venv: venv,
                refAudio: try makeFile("ref.wav"),
                refText: try makeFile("ref.txt"),
                engine: .voxcpm2
            )
        )

        XCTAssertEqual(report.engine, .voxcpm2)
        XCTAssertEqual(report.resolvedModelPath, model.path)
        XCTAssertTrue(report.isReady)
        XCTAssertTrue(report.missingKeys.isEmpty)
    }

    func testQwenStillRequiresSpeechTokenizer() throws {
        let model = try makeVoxModel()
        XCTAssertFalse(TTSService.isUsableModel(at: model.path, engine: .qwen))
        XCTAssertTrue(TTSService.isUsableModel(at: model.path, engine: .voxcpm2))
    }

    func testVoxDoesNotRequireReferenceTranscript() throws {
        let model = try makeVoxModel()
        let report = TTSService().setupReport(
            configuration: configuration(
                model: root.appendingPathComponent("unused"),
                voxModel: model,
                venv: try makeVenv(executable: true),
                refAudio: try makeFile("ref.wav"),
                refText: root.appendingPathComponent("missing.txt"),
                engine: .voxcpm2
            )
        )

        XCTAssertFalse(report.refTextExists)
        XCTAssertFalse(report.refTextRequired)
        XCTAssertTrue(report.isReady)
        XCTAssertFalse(report.missingKeys.contains("refText"))
    }

    func testCacheKeySeparatesEnginesAndVoxOptions() throws {
        let model = try makeVoxModel()
        var vox = configuration(
            model: root.appendingPathComponent("unused"),
            voxModel: model,
            venv: try makeVenv(executable: true),
            refAudio: try makeFile("ref.wav"),
            refText: try makeFile("ref.txt"),
            engine: .voxcpm2
        )
        let base = TTSService().cacheKey(text: "안녕하세요", configuration: vox)
        XCTAssertTrue(base.hasPrefix("vox-"))

        vox.vox.inferenceSteps = 16
        let faster = TTSService().cacheKey(text: "안녕하세요", configuration: vox)
        XCTAssertNotEqual(base, faster)

        vox.engine = .qwen
        XCTAssertTrue(TTSService().cacheKey(text: "안녕하세요", configuration: vox).hasPrefix("qwen-"))
    }

    func testQwenOptionsDoNotLeakIntoVoxRequest() throws {
        var vox = TTSService.Configuration(
            modelPath: "",
            venvPath: "",
            refAudioPath: "",
            refTextPath: "",
            language: "Korean",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
        vox.qwen.temperature = 0.5
        let voxOptions = TTSService.clientOptions(engine: .voxcpm2, configuration: vox)
        XCTAssertNil(voxOptions.temperature)
        XCTAssertNil(voxOptions.topP)
        XCTAssertEqual(voxOptions.inferenceSteps, 10)
        XCTAssertEqual(voxOptions.cfgValue, 2.0)
    }

    // MARK: Speed

    func testSpeedStretchingChangesDuration() throws {
        let source = root.appendingPathComponent("sine.wav")
        try writeSine(to: source, seconds: 1.0, sampleRate: 48_000)

        let stretched = try TTSService.applySpeed(to: source, factor: 1.25)
        XCTAssertEqual(stretched, 0.80, accuracy: 0.12)
        let measured = try XCTUnwrap(TTSService.duration(of: source))
        XCTAssertEqual(measured, 0.80, accuracy: 0.12)
    }

    // MARK: Reference transcript

    func testReferenceTextReadsTrimmedFileContents() throws {
        let file = root.appendingPathComponent("ref.txt")
        try Data("  재미있으셨다면 구독해 주세요!\n".utf8).write(to: file)

        XCTAssertEqual(
            TTSService.referenceText(at: file.path),
            "재미있으셨다면 구독해 주세요!"
        )
    }

    func testReferenceTextMissingOrEmptyIsNil() throws {
        XCTAssertNil(TTSService.referenceText(at: root.appendingPathComponent("missing.txt").path))

        let empty = root.appendingPathComponent("empty.txt")
        try Data(" \n".utf8).write(to: empty)
        XCTAssertNil(TTSService.referenceText(at: empty.path))
    }

    // MARK: Cache keys

    /// A system-voice fallback must never be stored under the engine key. It
    /// would be replayed as engine output after the model was installed.
    func testFallbackCacheKeyIsSeparateFromEngineKey() throws {
        let model = try makeModel(complete: true)
        let venv = try makeVenv(executable: true)
        let refAudio = try makeFile("ref.wav")
        let refText = try makeFile("ref.txt")
        let configuration = configuration(
            model: model,
            venv: venv,
            refAudio: refAudio,
            refText: refText
        )
        let service = TTSService()

        let engineKey = service.cacheKey(text: "안녕하세요", configuration: configuration)
        let fallbackKey = service.cacheKey(
            text: "안녕하세요",
            configuration: configuration,
            forceFallback: true
        )

        XCTAssertTrue(fallbackKey.hasPrefix("say-"))
        XCTAssertTrue(engineKey.hasPrefix("qwen-"))
        XCTAssertNotEqual(engineKey, fallbackKey)
    }

    // MARK: Cache maintenance

    func testTrimCacheDropsTakesOlderThanMaximumAge() throws {
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        try manager.createDirectory(at: cache, withIntermediateDirectories: true)
        let now = Date()
        let old = try makeCacheFile(cache, name: "old.wav", bytes: 10, modified: now.addingTimeInterval(-31 * 24 * 3600))
        let fresh = try makeCacheFile(cache, name: "fresh.wav", bytes: 10, modified: now.addingTimeInterval(-3600))

        TTSService.trimCache(at: cache, now: now, maximumBytes: 1_000_000)

        XCTAssertFalse(manager.fileExists(atPath: old.path))
        XCTAssertTrue(manager.fileExists(atPath: fresh.path))
    }

    func testTrimCacheEvictsOldestOverflowButKeepsRecentTakes() throws {
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        try manager.createDirectory(at: cache, withIntermediateDirectories: true)
        let now = Date()
        let oldest = try makeCacheFile(cache, name: "oldest.wav", bytes: 600, modified: now.addingTimeInterval(-10 * 24 * 3600))
        let older = try makeCacheFile(cache, name: "older.wav", bytes: 600, modified: now.addingTimeInterval(-5 * 24 * 3600))
        let today = try makeCacheFile(cache, name: "today.wav", bytes: 600, modified: now.addingTimeInterval(-3600))

        TTSService.trimCache(at: cache, now: now, maximumBytes: 700)

        // 1800 bytes over a 700 byte cap: both old takes go, the fresh one stays
        // because it is younger than the one-day retention floor.
        XCTAssertFalse(manager.fileExists(atPath: oldest.path))
        XCTAssertFalse(manager.fileExists(atPath: older.path))
        XCTAssertTrue(manager.fileExists(atPath: today.path))
    }

    func testTrimCacheLeavesUnrelatedFilesAlone() throws {
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        try manager.createDirectory(at: cache, withIntermediateDirectories: true)
        let notes = cache.appendingPathComponent("notes.txt")
        try Data("keep".utf8).write(to: notes)
        try manager.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -90 * 24 * 3600)],
            ofItemAtPath: notes.path
        )

        TTSService.trimCache(at: cache, maximumBytes: 0)

        XCTAssertTrue(manager.fileExists(atPath: notes.path))
    }

    // MARK: Fixtures

    private func configuration(
        model: URL,
        voxModel: URL? = nil,
        venv: URL,
        refAudio: URL,
        refText: URL,
        engine: TTSEngine = .qwen
    ) -> TTSService.Configuration {
        TTSService.Configuration(
            engine: engine,
            modelPath: model.path,
            voxModelPath: voxModel?.path ?? "",
            venvPath: venv.path,
            refAudioPath: refAudio.path,
            refTextPath: refText.path,
            language: "Korean",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
    }

    private func makeVoxModel() throws -> URL {
        let model = root.appendingPathComponent("vox-model", isDirectory: true)
        try manager.createDirectory(at: model, withIntermediateDirectories: true)
        try Data(#"{"architecture":"voxcpm2"}"#.utf8)
            .write(to: model.appendingPathComponent("config.json"))
        try Data([0]).write(to: model.appendingPathComponent("model.safetensors"))
        return model
    }

    private func writeSine(to url: URL, seconds: Double, sampleRate: Double) throws {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw XCTSkip("cannot create sine format")
        }
        let frames = AVAudioFrameCount(sampleRate * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw XCTSkip("cannot create sine buffer")
        }
        buffer.frameLength = frames
        if let channel = buffer.floatChannelData?[0] {
            for index in 0..<Int(frames) {
                channel[index] = sin(2 * .pi * 440 * Float(index) / Float(sampleRate)) * 0.2
            }
        }
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        try file.write(from: buffer)
    }

    private func makeModel(complete: Bool) throws -> URL {
        let model = root.appendingPathComponent("model", isDirectory: true)
        try manager.createDirectory(at: model, withIntermediateDirectories: true)
        if complete {
            try Data("{}".utf8).write(to: model.appendingPathComponent("config.json"))
            try Data([0]).write(to: model.appendingPathComponent("model.safetensors"))
            try manager.createDirectory(
                at: model.appendingPathComponent("speech_tokenizer", isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        return model
    }

    private func makeVenv(executable: Bool) throws -> URL {
        let venv = root.appendingPathComponent("venv", isDirectory: true)
        let bin = venv.appendingPathComponent("bin", isDirectory: true)
        try manager.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appendingPathComponent("python")
        try Data("#!/bin/sh\n".utf8).write(to: python)
        try manager.setAttributes(
            [.posixPermissions: executable ? 0o755 : 0o644],
            ofItemAtPath: python.path
        )
        return venv
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data("fixture".utf8).write(to: url)
        return url
    }

    private func makeCacheFile(_ directory: URL, name: String, bytes: Int, modified: Date) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(repeating: 0, count: bytes).write(to: url)
        try manager.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url
    }
}