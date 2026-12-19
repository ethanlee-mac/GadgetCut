import XCTest
@testable import GadgetCut

final class CaptionChunkerTests: XCTestCase {
    func testChunksRespectWordsPerChunkAndKeepPunctuation() {
        let text = "이 가격에 이 구성이라고? 정말 쓸 만할까?"
        XCTAssertEqual(
            CaptionChunker.chunks(text: text, wordsPerChunk: 1),
            ["이", "가격에", "이", "구성이라고?", "정말", "쓸", "만할까?"]
        )
        XCTAssertEqual(
            CaptionChunker.chunks(text: text, wordsPerChunk: 2),
            ["이 가격에", "이 구성이라고?", "정말 쓸", "만할까?"]
        )
        XCTAssertEqual(
            CaptionChunker.chunks(text: text, wordsPerChunk: 3),
            ["이 가격에 이", "구성이라고? 정말 쓸", "만할까?"]
        )
    }

    func testChunkTimingIsProportionalToCharacterCount() {
        let text = "one two three four"
        // Weights 3/3/5/4 = 15 characters.
        XCTAssertEqual(CaptionChunker.caption(text: text, progress: 0.0, wordsPerChunk: 1), "one")
        XCTAssertEqual(CaptionChunker.caption(text: text, progress: 0.21, wordsPerChunk: 1), "two")
        XCTAssertEqual(CaptionChunker.caption(text: text, progress: 0.50, wordsPerChunk: 1), "three")
        XCTAssertEqual(CaptionChunker.caption(text: text, progress: 0.99, wordsPerChunk: 1), "four")
        XCTAssertEqual(CaptionChunker.caption(text: text, progress: 1.0, wordsPerChunk: 1), "four")
    }

    func testSingleWordAndEmptyText() {
        XCTAssertEqual(CaptionChunker.caption(text: "하나", progress: 0.4, wordsPerChunk: 1), "하나")
        XCTAssertEqual(CaptionChunker.caption(text: "   ", progress: 0.4, wordsPerChunk: 1), "")
        XCTAssertTrue(CaptionChunker.chunks(text: "", wordsPerChunk: 2).isEmpty)
    }

    func testWordsPerChunkIsClamped() {
        XCTAssertEqual(CaptionChunker.chunks(text: "a b c", wordsPerChunk: 0).count, 3)
        XCTAssertEqual(CaptionChunker.chunks(text: "a b c d e", wordsPerChunk: 99), ["a b c", "d e"])
    }

    func testChunkStartMatchesCaptionSelection() {
        let text = "one two three four"
        // Character weights: one(3) two(3) three(5) four(4), total 15.
        XCTAssertEqual(CaptionChunker.chunkStart(text: text, progress: 0.0, wordsPerChunk: 1), 0, accuracy: 0.0001)
        XCTAssertEqual(CaptionChunker.chunkStart(text: text, progress: 0.21, wordsPerChunk: 1), 3.0 / 15.0, accuracy: 0.0001)
        XCTAssertEqual(CaptionChunker.chunkStart(text: text, progress: 0.50, wordsPerChunk: 1), 6.0 / 15.0, accuracy: 0.0001)
        XCTAssertEqual(CaptionChunker.chunkStart(text: text, progress: 1.0, wordsPerChunk: 1), 11.0 / 15.0, accuracy: 0.0001)
        // A single chunk always starts at the beginning of the scene.
        XCTAssertEqual(CaptionChunker.chunkStart(text: "하나", progress: 0.7, wordsPerChunk: 1), 0)
    }

    func testOldSubtitleSettingsDecodeWithWordCaptionsOff() throws {
        let data = Data(#"{"styles":[],"positions":[]}"#.utf8)
        let settings = try JSONDecoder().decode(SubtitleSettings.self, from: data)
        XCTAssertFalse(settings.wordByWord)
        XCTAssertEqual(settings.wordsPerCaption, 1)
        XCTAssertEqual(settings.style(for: .landscape).presetID, StylePreset.pricePunch.id)
    }

    func testSubtitleSettingsRoundTripKeepsWordCaptionSettings() throws {
        var settings = SubtitleSettings()
        settings.wordByWord = true
        settings.wordsPerCaption = 3
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(SubtitleSettings.self, from: data)
        XCTAssertTrue(decoded.wordByWord)
        XCTAssertEqual(decoded.wordsPerCaption, 3)
    }
}