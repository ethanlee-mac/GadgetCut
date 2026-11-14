import XCTest
@testable import GadgetCut

final class SubtitleRendererTests: XCTestCase {
    private let renderer = SubtitleRenderer()
    private let longKorean = "노트북, 폰, 태블릿까지 4대를 동시에 충전합니다. USB-C 3포트에 USB-A 1포트 구성입니다."

    func testPortraitLongSentenceKeepsEveryWordInThreeLines() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        style.fontSize = 64
        style.maxWidthRatio = 0.80

        let layout = try XCTUnwrap(renderer.layout(text: longKorean, style: style, aspect: .portrait))

        XCTAssertLessThanOrEqual(layout.lines.count, 3)
        XCTAssertEqual(layout.lines.joined(separator: " "), longKorean)
        XCTAssertGreaterThanOrEqual(layout.fontSize, 28)
        XCTAssertLessThanOrEqual(layout.fontSize, 64)
    }

    func testLandscapeLongSentenceKeepsEveryWordInTwoLines() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .landscape)
        style.fontSize = 58
        style.maxWidthRatio = 0.80

        let layout = try XCTUnwrap(renderer.layout(text: longKorean, style: style, aspect: .landscape))

        XCTAssertLessThanOrEqual(layout.lines.count, 2)
        XCTAssertEqual(layout.lines.joined(separator: " "), longKorean)
    }

    func testNarrowPortraitKeepsTheEndOfAnEightyCharacterSentence() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        style.fontSize = 64
        style.maxWidthRatio = 0.60
        let text = "140W PD3.1 고속 충전 지원 이 충전기는 최대 140W의 고출력을 지원하며, USB PD3.1 프로토콜을 기반으로 빠른 충전이 가능합니다."

        let layout = try XCTUnwrap(renderer.layout(text: text, style: style, aspect: .portrait))

        XCTAssertEqual(layout.lines.joined(separator: " "), text)
        XCTAssertFalse(layout.lines.contains { $0.hasSuffix("…") })
        XCTAssertGreaterThanOrEqual(layout.fontSize, 28)
    }

    func testExplicitNewlineStartsANewSubtitleLine() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        style.maxWidthRatio = 0.80

        let layout = try XCTUnwrap(
            renderer.layout(text: "첫 문장입니다.\n둘째 문장입니다.", style: style, aspect: .portrait)
        )

        XCTAssertEqual(layout.lines, ["첫 문장입니다.", "둘째 문장입니다."])
    }

    func testWhitespaceIsCollapsedWithinEachHardLine() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        style.maxWidthRatio = 0.80

        let layout = try XCTUnwrap(renderer.layout(text: "  첫 줄\n둘째   줄  ", style: style, aspect: .portrait))

        XCTAssertEqual(layout.lines, ["첫 줄", "둘째 줄"])
    }

    func testHardLineWrapsBeforeTheNextHardLine() throws {
        var style = SubtitleStyle.preset(StylePreset.pricePunch.id, aspect: .portrait)
        style.fontSize = 64
        style.maxWidthRatio = 0.80
        let text = "노트북, 폰, 태블릿까지 4대를 동시에 충전합니다.\nUSB-C 3포트에 USB-A 1포트 구성입니다."

        let layout = try XCTUnwrap(renderer.layout(text: text, style: style, aspect: .portrait))

        XCTAssertLessThanOrEqual(layout.lines.count, 3)
        let firstBreak = try XCTUnwrap(layout.lines.firstIndex(of: "USB-C 3포트에 USB-A 1포트 구성입니다.")
            ?? layout.lines.firstIndex(where: { $0.hasPrefix("USB-C") }))
        XCTAssertGreaterThan(firstBreak, 0)
        XCTAssertTrue(layout.lines[..<firstBreak].joined(separator: " ").hasSuffix("충전합니다."))
    }

    func testEmptyTextReturnsNoLayout() {
        XCTAssertNil(renderer.layout(text: "   \n ", style: SubtitleStyle(), aspect: .portrait))
    }
}
