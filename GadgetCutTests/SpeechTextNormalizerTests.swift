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
}
