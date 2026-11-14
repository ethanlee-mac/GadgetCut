import XCTest
@testable import GadgetCut

final class PronunciationTests: XCTestCase {
    func testDictionaryRewritesSpokenInputOnly() {
        XCTAssertEqual(PronunciationDictionary.apply("가젯컷 가젯"), "가제트 컷 가제트")
        XCTAssertEqual(
            PronunciationDictionary.apply("USB-C 140W GaN"),
            "유에스비 씨 백사십 와트 갈륨 나이트라이드"
        )
        XCTAssertEqual(PronunciationDictionary.apply("PD 3.1"), "피디 쓰리 포인트 원")
    }

    func testDictionaryIsCaseInsensitive() {
        XCTAssertEqual(PronunciationDictionary.apply("gan"), "갈륨 나이트라이드")
        XCTAssertEqual(PronunciationDictionary.apply("ugreen"), "유그린")
    }

    func testLongerSourceIsAppliedBeforeShorterSource() {
        let entries = [
            PronunciationEntry(source: "USB", spoken: "유에스비"),
            PronunciationEntry(source: "USB-C", spoken: "유에스비 씨")
        ]
        XCTAssertEqual(
            PronunciationDictionary.apply("USB-C and USB", entries: entries),
            "유에스비 씨 and 유에스비"
        )
    }

    func testCustomEntriesWorkAndBlankEntriesAreIgnored() {
        let entries = [
            PronunciationEntry(source: "ZEN", spoken: "젠"),
            PronunciationEntry(source: "  ", spoken: "버려짐"),
            PronunciationEntry(source: "무시", spoken: "")
        ]
        XCTAssertEqual(
            PronunciationDictionary.apply("ZEN 무시", entries: entries),
            "젠 무시"
        )
    }

    func testLatinBoundariesKeepUnrelatedWordsIntact() {
        XCTAssertEqual(
            PronunciationDictionary.apply("CMOS and 10CM"),
            "CMOS and 10센치미터"
        )
        XCTAssertEqual(PronunciationDictionary.apply("PD 3.10"), "PD 3.10")
    }

    func testEmptyEntryListLeavesTextUntouched() {
        XCTAssertEqual(
            PronunciationDictionary.apply("USB-C GaN", entries: []),
            "USB-C GaN"
        )
    }

    func testUnknownTextIsUnchanged() {
        XCTAssertEqual(PronunciationDictionary.apply("일반 문장"), "일반 문장")
    }

    func testMigrationUpdatesOldBrandDefaultOnly() {
        let entries = [
            PronunciationEntry(source: "가젯컷", spoken: "가제트컷", example: "가젯컷"),
            PronunciationEntry(source: "USB-C", spoken: "유에스비 씨")
        ]
        let migrated = PronunciationDictionary.migrate(entries, from: 1)
        XCTAssertEqual(migrated[0].spoken, "가제트 컷")
        XCTAssertEqual(migrated[1].spoken, "유에스비 씨")
        XCTAssertEqual(PronunciationDictionary.migrate(entries, from: 2)[0].spoken, "가제트컷")
    }
}
