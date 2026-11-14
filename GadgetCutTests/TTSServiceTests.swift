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

    // MARK: Fixtures

    private func configuration(
        model: URL,
        venv: URL,
        refAudio: URL,
        refText: URL
    ) -> TTSService.Configuration {
        TTSService.Configuration(
            modelPath: model.path,
            venvPath: venv.path,
            refAudioPath: refAudio.path,
            refTextPath: refText.path,
            language: "Korean",
            speed: 1.0,
            applyDictionary: false,
            allowFallback: true
        )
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
}