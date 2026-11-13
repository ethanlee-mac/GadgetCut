import XCTest
@testable import GadgetCut

final class PronunciationTests: XCTestCase {
    func testDictionaryRewritesSpokenInputOnly() {
        XCTAssertEqual(PronunciationDictionary.apply("가젯컷 가젯"), "가제트컷 가제트")
        XCTAssertEqual(PronunciationDictionary.apply("USB-C 140W GaN"), "유에스비 씨 백사십 와트 질화갈륨")
        XCTAssertEqual(PronunciationDictionary.apply("PD 3.1"), "피디 쓰리 포인트 원")
    }

    func testDictionaryIsCaseInsensitive() {
        XCTAssertEqual(PronunciationDictionary.apply("gan"), "질화갈륨")
        XCTAssertEqual(PronunciationDictionary.apply("ugreen"), "유그린")
    }

    func testUnknownTextIsUnchanged() {
        XCTAssertEqual(PronunciationDictionary.apply("일반 문장"), "일반 문장")
    }
}
