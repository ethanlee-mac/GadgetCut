import XCTest
@testable import GadgetCut

final class SpeechTextNormalizerTests: XCTestCase {
    func testThreePartKorean() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("11 × 11 × 5 cm", language: "ko"),
            "가로 11센티미터, 세로 11센티미터, 높이 5센티미터"
        )
    }

    func testThreePartInsideSentence() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("크기는 11 × 11 × 5cm입니다.", language: "ko"),
            "크기는 가로 11센티미터, 세로 11센티미터, 높이 5센티미터입니다."
        )
    }

    func testNoUnit() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("11×11×5", language: "ko"),
            "가로 11, 세로 11, 높이 5"
        )
    }

    func testTwoPartWithSpacedX() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("30 x 20 cm", language: "ko"),
            "가로 30센티미터, 세로 20센티미터"
        )
    }

    func testMillimeters() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("120 × 80 × 15 mm", language: "ko"),
            "가로 120밀리미터, 세로 80밀리미터, 높이 15밀리미터"
        )
    }

    func testEnglish() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("11 x 11 x 5 cm", language: "en"),
            "11 centimeters wide, 11 centimeters deep, 5 centimeters tall"
        )
    }

    func testAlreadySpokenTextIsUntouched() {
        let spoken = "가로 11센티미터, 세로 11센티미터, 높이 5센티미터"
        XCTAssertEqual(SpeechTextNormalizer.normalize(spoken, language: "ko"), spoken)
    }

    func testTrailingMultiplier() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("3× 줌으로 당겨서 봅니다", language: "ko"),
            "3배 줌으로 당겨서 봅니다"
        )
    }

    func testModelNumberSurvives() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("128x64 해상도", language: "ko"),
            "128x64 해상도"
        )
    }

    func testEmptyText() {
        XCTAssertEqual(SpeechTextNormalizer.normalize("", language: "ko"), "")
    }

    func testCurrencyCodePrefix() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("가격은 USD 8.11입니다.", language: "ko"),
            "가격은 8.11 달러입니다."
        )
    }

    func testSpacedUsDollarPrefix() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("가격은 US $263.74입니다.", language: "ko"),
            "가격은 263.74 달러입니다."
        )
    }

    func testBrightnessReadsAsNits() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("350cd/m² 밝기", language: "ko"),
            "350니트 밝기"
        )
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("350 cd/m2 panel", language: "en"),
            "350 nits panel"
        )
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("밝기 350cd/m², 2560×1080 해상도", language: "ko"),
            "밝기 350니트, 가로 2560, 세로 1080 해상도"
        )
    }

    func testCurrencySymbolPrefix() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("$8.11", language: "ko"),
            "8.11 달러"
        )
    }

    func testCurrencyCodeSuffix() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("8.11 USD", language: "ko"),
            "8.11 달러"
        )
    }

    func testCurrencyEnglish() {
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("US$1,299.99", language: "en"),
            "1,299.99 dollars"
        )
    }

    func testWonAndEuro() {
        XCTAssertEqual(SpeechTextNormalizer.normalize("₩12000", language: "ko"), "12000 원")
        XCTAssertEqual(SpeechTextNormalizer.normalize("EUR 5", language: "en"), "5 euros")
    }

    func testSpokenMoneyIsUntouched() {
        let spoken = "8.11 달러"
        XCTAssertEqual(SpeechTextNormalizer.normalize(spoken, language: "ko"), spoken)
    }

    func testCustomMoneyWordFromSettings() {
        var rules = SpeechTextNormalizer.Rules.default
        rules.dollar = "불"
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("USD 8.11", language: "ko", rules: rules),
            "8.11 불"
        )
    }

    func testDimensionsCanStayAsWritten() {
        var rules = SpeechTextNormalizer.Rules.default
        rules.readsDimensions = false
        XCTAssertEqual(
            SpeechTextNormalizer.normalize("11 × 11 × 5 cm", language: "ko", rules: rules),
            "11 × 11 × 5 cm"
        )
    }

    func testRulesAffectCacheToken() {
        var rules = SpeechTextNormalizer.Rules.default
        let before = rules.cacheToken
        rules.dollar = "불"
        XCTAssertNotEqual(before, rules.cacheToken)
    }
}
