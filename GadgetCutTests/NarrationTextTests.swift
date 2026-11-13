import XCTest
@testable import GadgetCut

final class NarrationTextTests: XCTestCase {
    private let garbledFeatures = [
        "인증서CE 인증서고농도 화학 물질없음",
        "지능형 충전예디스플레이 화면예",
        "적용된 고속 충전 프로토콜Samsung Adaptive Fast Charge,USB PD,Qualcomm Quick Charge,BC1.2,Huawei FCP"
    ]

    private let productDescription = """
    140W PD3.1 고속 충전 지원 이 충전기는 최대 140W의 고출력을 지원하며, USB PD3.1 프로토콜을 기반으로 빠른 충전이 가능합니다.
    4개의 자동 감김식 USB-C 케이블 탑재 제품에는 4개의 USB-C 케이블이 포함되어 있으며, 자동 감김 구조로 사용 후 정리가 간편합니다.
    TFT 디스플레이로 충전 상태 확인 TFT 디스플레이를 탑재하여 현재 충전 전류, 전압, 충전 상태를 실시간으로 확인할 수 있습니다.
    """

    func testDescriptionProseBeatsGarbledFeatureSpecs() {
        let lines = NarrationText.lines(features: garbledFeatures, description: productDescription, limit: 3)

        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("140W PD3.1"))
        XCTAssertTrue(lines[1].hasPrefix("4개의"))
        XCTAssertTrue(lines[2].hasPrefix("TFT"))
        XCTAssertFalse(lines.contains { $0.contains("인증서") })
    }

    func testFeaturesAreUsedWhenDescriptionIsMissing() {
        let features = ["140W output", "8-port hub", "TFT display"]
        let lines = NarrationText.lines(features: features, description: nil, limit: 3)
        XCTAssertEqual(lines, features)
    }

    func testSentenceSplitterKeepsDecimalVersionsIntact() {
        let lines = NarrationText.lines(
            features: [],
            description: "PD 3.1 charging is supported. The display shows live wattage.",
            limit: 2
        )
        XCTAssertEqual(lines.first, "PD 3.1 charging is supported.")
    }

    func testLongSentenceIsShortenedAtClauseBoundary() {
        let lines = NarrationText.lines(features: [], description: productDescription, limit: 1)
        let line = lines[0]

        XCTAssertLessThanOrEqual(line.count, 80)
        XCTAssertTrue(line.hasSuffix("지원하며"), "should end on the clause, not mid-word: \(line)")
    }

    func testShortTitleKeepsOnlyTheFirstSegment() {
        XCTAssertEqual(
            NarrationText.shortTitle("ASOMETECH 충전 스테이션, 4개의 자동 감김식 USB-C 케이블, TFT 디스플레이"),
            "ASOMETECH 충전 스테이션"
        )
        XCTAssertEqual(
            NarrationText.shortTitle("ASOMETECH 140W GaN 충전 스테이션"),
            "ASOMETECH 140W GaN 충전 스테이션"
        )
    }

    @MainActor
    func testLocalDraftUsesDescriptionAndShortTitle() {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "ASOMETECH 충전 스테이션, 4개의 자동 감김식 USB-C 케이블, TFT 디스플레이",
            priceText: "USD 46.10",
            images: ["https://example.com/1.jpg"],
            features: garbledFeatures,
            description: productDescription
        ))
        let draft = ScriptService().localDraft(product: product, language: .ko)

        XCTAssertFalse(draft.scenes.contains { $0.text.contains("인증서") })
        XCTAssertTrue(draft.scenes.contains { $0.kind == .feature && $0.text.hasPrefix("140W PD3.1") })
        XCTAssertTrue(draft.scenes.contains { $0.kind == .price && $0.text == "ASOMETECH 충전 스테이션, 지금 USD 46.10예요" })
    }

    func testCapRespectsLimitAtWordBoundary() {
        let text = "This is a deliberately long narration sentence that should be shortened before it becomes a subtitle line"
        let capped = NarrationText.cap(text, limit: 40)
        XCTAssertLessThanOrEqual(capped.count, 40)
        XCTAssertFalse(capped.hasSuffix(" "))
        XCTAssertFalse(capped.hasSuffix("sub"), "must not cut mid-word: \(capped)")
    }

    func testFirstKeywordSkipsNumbersAndUnits() {
        XCTAssertEqual(NarrationText.firstKeyword("140W PD3.1 charging is supported."), "charging")
        XCTAssertNil(NarrationText.firstKeyword("140W 3.1"))
    }

    @MainActor
    func testLocalRewriteIsDeterministicAndChangesTheScene() {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "ASOMETECH 충전 스테이션, 4개의 자동 감김식 USB-C 케이블, TFT 디스플레이",
            priceText: "USD 46.10",
            images: ["https://example.com/1.jpg"],
            features: garbledFeatures,
            description: productDescription
        ))
        let service = ScriptService()
        let draft = service.localDraft(product: product, language: .ko)
        let scenes = SceneFactory.scenes(from: draft, product: product)
        guard let hook = scenes.first(where: { $0.kind == .hook }) else {
            return XCTFail("local draft must contain a hook scene")
        }

        let first = service.localRewrite(product: product, scene: hook, allScenes: scenes, language: .ko)
        let second = service.localRewrite(product: product, scene: hook, allScenes: scenes, language: .ko)

        XCTAssertEqual(first, second)
        XCTAssertNotEqual(first.text, hook.text)
        XCTAssertLessThanOrEqual(first.text.count, 80)
        guard let keyword = first.keyword else {
            return XCTFail("rewritten hook should highlight the price")
        }
        XCTAssertTrue(first.text.contains(keyword), "keyword must appear in the sentence: \(keyword) / \(first.text)")
    }

    @MainActor
    func testLocalRewriteFeatureAvoidsRepeatingSiblingScenes() {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "ASOMETECH 충전 스테이션, 4개의 자동 감김식 USB-C 케이블, TFT 디스플레이",
            priceText: "USD 46.10",
            images: ["https://example.com/1.jpg"],
            features: ["140W output", "8-port hub", "TFT display"],
            description: nil
        ))
        let service = ScriptService()
        let draft = service.localDraft(product: product, language: .en)
        let scenes = SceneFactory.scenes(from: draft, product: product)
        guard let feature = scenes.first(where: { $0.kind == .feature }) else {
            return XCTFail("local draft must contain a feature scene")
        }

        let rewrite = service.localRewrite(product: product, scene: feature, allScenes: scenes, language: .en)
        XCTAssertNotEqual(rewrite.text, feature.text)
        XCTAssertFalse(scenes.filter { $0.id != feature.id }.map(\.text).contains(rewrite.text))
        XCTAssertLessThanOrEqual(rewrite.text.count, 80)
    }

    func testDecodeRewriteAcceptsFencedJSONAndFixesStaleKeyword() throws {
        let raw = """
        ```json
        {"text": "This 140W charger is smaller than it looks", "keyword": "nonexistent"}
        ```
        """
        let rewrite = try PromptLibrary.decodeRewrite(raw)
        XCTAssertEqual(rewrite.text, "This 140W charger is smaller than it looks")
        XCTAssertEqual(rewrite.keyword, "This")
    }

    func testDecodeRewriteRejectsEmptyOrTooShortText() {
        XCTAssertThrowsError(try PromptLibrary.decodeRewrite(#"{"text":"short"}"#))
        XCTAssertThrowsError(try PromptLibrary.decodeRewrite("not json"))
    }
}