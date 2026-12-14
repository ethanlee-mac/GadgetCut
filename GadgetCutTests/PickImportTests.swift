import XCTest
@testable import GadgetCut

final class PickImportTests: XCTestCase {
    private let validJSON = """
    {
      "v": 2,
      "url": "https://example.com/item/1",
      "marketplace": "aliexpress",
      "title": "Test charger",
      "priceText": "USD 46.10",
      "images": ["https://example.com/a.jpg", "https://example.com/b.jpg"],
      "features": ["140W output", "8 ports"],
      "videos": ["https://example.com/a.mp4"],
      "description": "A test product."
    }
    """

    func testDecodesPickV2() throws {
        let payload = try PickImportService.decode(text: validJSON)
        XCTAssertEqual(payload.v, 2)
        XCTAssertEqual(payload.title, "Test charger")
        XCTAssertEqual(payload.resolvedPrice, "USD 46.10")
        XCTAssertEqual(payload.images.count, 2)
        XCTAssertEqual(payload.videos.count, 1)
        XCTAssertTrue(payload.aiSummary.isEmpty)
    }

    func testDecodesAiSummaryArrayAndStripsListMarkers() throws {
        let json = validJSON.replacingOccurrences(
            of: "\"description\": \"A test product.\"",
            with: """
            "description": "A test product.",
            "aiSummary": ["- 46dB hybrid ANC", "2) 34시간 재생", "- 46dB hybrid ANC"]
            """
        )
        let payload = try PickImportService.decode(text: json)
        XCTAssertEqual(payload.aiSummary, ["46dB hybrid ANC", "34시간 재생"])
    }

    func testDecodesAiSummarySnakeCaseString() throws {
        let json = validJSON.replacingOccurrences(
            of: "\"description\": \"A test product.\"",
            with: """
            "description": "A test product.",
            "ai_summary": "Bluetooth 5.3 with LDAC\\n6 microphones for calls"
            """
        )
        let payload = try PickImportService.decode(text: json)
        XCTAssertEqual(payload.aiSummary, ["Bluetooth 5.3 with LDAC", "6 microphones for calls"])
    }

    func testDecodesSummaryFallbackKey() throws {
        let json = validJSON.replacingOccurrences(
            of: "\"description\": \"A test product.\"",
            with: """
            "description": "A test product.",
            "summary": ["Up to 34 hours of playback"]
            """
        )
        let payload = try PickImportService.decode(text: json)
        XCTAssertEqual(payload.aiSummary, ["Up to 34 hours of playback"])
    }

    func testAiSummaryRoundTripsThroughEncode() throws {
        let payload = PickPayload(
            v: 2,
            title: "Test",
            images: ["https://example.com/a.jpg"],
            aiSummary: ["46dB ANC"]
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(PickPayload.self, from: data)
        XCTAssertEqual(decoded.aiSummary, ["46dB ANC"])
    }

    func testProductLinkPrefersOriginalUrl() throws {
        let json = validJSON.replacingOccurrences(
            of: "\"url\": \"https://example.com/item/1\"",
            with: "\"url\": \"https://example.com/short/abc\", \"originalUrl\": \"https://www.example.com/product/1\""
        )
        let payload = try PickImportService.decode(text: json)
        XCTAssertEqual(payload.productLink, "https://www.example.com/product/1")
    }

    func testProductLinkFallsBackToUrlForOlderPayloads() throws {
        let payload = try PickImportService.decode(text: validJSON)
        XCTAssertEqual(payload.productLink, "https://example.com/item/1")
    }

    func testVersionOneBlocks() throws {        let json = validJSON.replacingOccurrences(of: "\"v\": 2", with: "\"v\": 1")
        let payload = try PickImportService.decode(text: json)
        let report = PickImportService.validate(payload)
        XCTAssertNotNil(report.blockingError)
        XCTAssertEqual(report.blockingError?.category, .input)
        XCTAssertTrue(report.checks.contains { $0.severity == .error && $0.titleKey == "import.check.schema" })
    }

    func testMissingTitleAndMediaBlock() {
        let payload = PickPayload(v: 2, title: "   ", images: [], videos: [])
        let report = PickImportService.validate(payload)
        XCTAssertNotNil(report.blockingError)
        XCTAssertEqual(report.blockingCount, 2)
    }

    func testMissingDescriptionOnlyWarns() throws {
        var payload = try PickImportService.decode(text: validJSON)
        payload.description = nil
        let report = PickImportService.validate(payload)
        XCTAssertNil(report.blockingError)
        XCTAssertTrue(report.checks.contains { $0.titleKey == "import.check.description" && $0.severity == .warning })
        XCTAssertGreaterThan(report.score, 0)
    }

    func testDuplicateImagesWarn() throws {
        var payload = try PickImportService.decode(text: validJSON)
        payload.images.append(payload.images[0])
        let report = PickImportService.validate(payload)
        XCTAssertNil(report.blockingError)
        XCTAssertTrue(report.checks.contains { $0.titleKey == "import.check.duplicates" })
    }

    func testVideoOnlyWarnsButPasses() {
        let payload = PickPayload(v: 2, title: "Clip only", images: [], videos: ["https://example.com/a.mp4"])
        let report = PickImportService.validate(payload)
        XCTAssertNil(report.blockingError)
        XCTAssertTrue(report.checks.contains { $0.titleKey == "import.check.imagesMissing" })
    }

    func testMakeProductPreservesSelection() throws {
        let payload = try PickImportService.decode(text: validJSON)
        let product = PickImportService.makeProduct(from: payload)
        XCTAssertEqual(product.media.count, 3)
        XCTAssertEqual(product.selectedImageIDs.count, 2)
        XCTAssertEqual(product.selectedImages.count, 2)
        XCTAssertEqual(product.source.title, payload.title)
    }

    func testMakeProjectDefaults() throws {
        let product = PickImportService.makeProduct(from: try PickImportService.decode(text: validJSON))
        let project = PickImportService.makeProject(from: product)
        XCTAssertEqual(project.aspect, .landscape)
        XCTAssertEqual(project.stylePresetID, StylePreset.pricePunch.id)
        XCTAssertEqual(project.subtitle.position(for: .landscape).y, 0.84, accuracy: 0.0001)
        XCTAssertEqual(project.subtitle.position(for: .portrait).y, 0.76, accuracy: 0.0001)
        XCTAssertTrue(project.scenes.isEmpty)
    }

    func testInvalidJSONThrowsAppError() {
        XCTAssertThrowsError(try PickImportService.decode(text: "not json")) { error in
            guard let appError = error as? AppError else {
                return XCTFail("Expected AppError, got \(error)")
            }
            XCTAssertEqual(appError.code, "E-MAC-INPUT-0001")
        }
    }

    func testPriceFallbackToPriceKey() throws {
        let json = """
        {"v": 2, "title": "X", "price": "USD 9.99", "images": ["https://example.com/a.jpg"]}
        """
        let payload = try PickImportService.decode(text: json)
        XCTAssertEqual(payload.priceText, "USD 9.99")
    }

    /// The sample in docs/samples is the copy-paste starting point in the
    /// import guide, so it must keep passing validation as the schema grows.
    func testDocumentedSampleDecodesAndValidates() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let sample = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs/samples/pick-sample.json")
        let payload = try PickImportService.decode(Data(contentsOf: sample))

        XCTAssertEqual(payload.v, 2)
        XCTAssertEqual(payload.images.count, 8)
        XCTAssertEqual(payload.videos.count, 1)
        XCTAssertEqual(payload.productLink, "https://example.com/products/aurora-desk-lamp")
        XCTAssertNil(PickImportService.validate(payload).blockingError)
        XCTAssertEqual(PickImportService.makeProduct(from: payload).media.count, 9)

        // The in-app `샘플 JSON으로 시작` button must ship the same payload.
        let bundled = try PickImportService.decode(text: PickImportService.sampleJSON)
        XCTAssertEqual(bundled, payload)
    }
}
