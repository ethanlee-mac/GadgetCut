import XCTest
@testable import GadgetCut

final class ExportExtrasTests: XCTestCase {
    private func makeScene(_ kind: SceneKind, _ text: String, _ duration: Double) -> Scene {
        Scene(productID: nil, kind: kind, text: text, keyword: nil, mediaID: nil, duration: duration)
    }

    func testTimestampFormatAndRollover() {
        XCTAssertEqual(ExportExtras.timestamp(0), "00:00:00,000")
        XCTAssertEqual(ExportExtras.timestamp(3.1), "00:00:03,100")
        XCTAssertEqual(ExportExtras.timestamp(3661.234), "01:01:01,234")
        XCTAssertEqual(ExportExtras.timestamp(-2), "00:00:00,000")
    }

    func testSRTSkipsCardsAndNumbersCues() throws {
        let intro = makeScene(.intro, "제목 카드", 2.0)
        let hook = makeScene(.hook, "이게 $46.10라고?", 3.1)
        let price = makeScene(.price, "ASOMETECH 충전 스테이션, 지금 USD 46.10예요", 4.0)
        let outro = makeScene(.outro, "다음 영상에서 만나요", 2.5)
        let timeline = TimelineBuilder.build(scenes: [intro, hook, price, outro])

        let srt = ExportExtras.srt(timeline: timeline)

        XCTAssertFalse(srt.contains("제목 카드"), "intro cards draw their own text")
        XCTAssertFalse(srt.contains("다음 영상에서 만나요"), "outro cards draw their own text")
        XCTAssertTrue(srt.hasPrefix("1\n00:00:02,000 --> 00:00:05,100\n이게 $46.10라고?"))
        XCTAssertTrue(srt.contains("\n2\n00:00:05,100 --> 00:00:09,100\nASOMETECH 충전 스테이션"))
        XCTAssertTrue(srt.hasSuffix("\n"))
    }

    func testSRTPreservesMultilineSceneText() {
        let scene = makeScene(.feature, "첫 줄\n둘째 줄", 3.0)
        let timeline = TimelineBuilder.build(scenes: [scene])
        XCTAssertTrue(ExportExtras.srt(timeline: timeline).contains("첫 줄\n둘째 줄"))
    }

    func testDescriptionContainsFactsAndLink() {
        var payload = PickPayload(
            v: 2,
            url: "https://example.com/item",
            marketplace: "aliexpress",
            title: "ASOMETECH 충전 스테이션, 140W",
            brand: "ASOMETECH",
            priceText: "USD 46.10",
            images: [],
            features: [],
            videos: [],
            description: "140W PD3.1 고속 충전을 지원합니다. 4개의 USB-C 케이블이 들어 있습니다."
        )
        payload.affiliateUrl = "https://affiliate.example.com/buy"
        let product = Product(source: payload, media: [])
        let project = Project(
            title: "ASOMETECH 충전 스테이션",
            products: [product],
            scenes: [makeScene(.hook, "이게 $46.10라고?", 3.0)]
        )

        let text = ExportExtras.description(project: project, language: .ko, channelName: "Gadget Lab")

        XCTAssertTrue(text.hasPrefix("ASOMETECH 충전 스테이션\n\n"))
        XCTAssertTrue(text.contains("가격: USD 46.10"))
        XCTAssertTrue(text.contains("판매처: ALIEXPRESS"))
        XCTAssertTrue(text.contains("140W PD3.1 고속 충전을 지원합니다."))
        XCTAssertTrue(text.contains("구매 링크: https://affiliate.example.com/buy"))
        XCTAssertTrue(text.contains("제휴 링크"))
        XCTAssertTrue(text.contains("#GadgetLab"))
        XCTAssertTrue(text.contains("#ASOMETECH"))
        XCTAssertFalse(text.contains("#GadgetCut"), "app branding must never leak into the description")
        XCTAssertFalse(text.contains("https://example.com/item"), "affiliate link should win")
    }

    func testPurchaseLinkPrefersAffiliateThenOriginalThenCanonicalURL() throws {
        var payload = PickPayload(
            v: 2,
            url: "https://example.com/short",
            title: "QCY MeloBuds Pro",
            images: [],
            features: [],
            videos: []
        )
        payload.originalUrl = "https://example.com/item/1005007259542837.html"
        payload.affiliateUrl = "https://s.click.example.com/e/_c4oUQQtf"

        XCTAssertEqual(
            ExportExtras.purchaseLink(source: payload),
            "https://s.click.example.com/e/_c4oUQQtf",
            "affiliate link must replace the original marketplace link"
        )

        payload.affiliateUrl = nil
        XCTAssertEqual(
            ExportExtras.purchaseLink(source: payload),
            "https://example.com/item/1005007259542837.html"
        )

        payload.originalUrl = nil
        XCTAssertEqual(ExportExtras.purchaseLink(source: payload), "https://example.com/short")
        XCTAssertNil(ExportExtras.purchaseLink(source: nil))
    }

    func testDescriptionUsesAffiliateLinkEvenWhenOriginalURLExists() throws {
        var payload = PickPayload(
            v: 2,
            url: "https://ko.aliexpress.com/item/1005007259542837.html",
            title: "QCY MeloBuds Pro ANC",
            images: [],
            features: [],
            videos: []
        )
        payload.originalUrl = "https://ko.aliexpress.com/item/1005007259542837.html"
        payload.affiliateUrl = " https://s.click.aliexpress.com/e/_c4oUQQtf "
        let project = Project(
            title: "QCY MeloBuds Pro ANC",
            products: [Product(source: payload, media: [])],
            scenes: []
        )

        let text = ExportExtras.description(project: project, language: .ko)

        XCTAssertTrue(text.contains("구매 링크: https://s.click.aliexpress.com/e/_c4oUQQtf"), text)
        XCTAssertFalse(text.contains("구매 링크: https://ko.aliexpress.com"), text)
        XCTAssertTrue(text.contains("제휴 링크"))
    }

    func testDescriptionPutsLinkBeforeLongTextAndOmitsDisclosureWithoutAffiliate() throws {
        var payload = PickPayload(
            v: 2,
            url: "https://example.com/item",
            title: "Plain charger",
            images: [],
            features: [],
            videos: [],
            description: String(repeating: "Long source description. ", count: 40)
        )
        payload.affiliateUrl = nil
        let project = Project(
            title: "Plain charger",
            products: [Product(source: payload, media: [])],
            scenes: []
        )

        let text = ExportExtras.description(project: project, language: .en)

        let linkRange = try XCTUnwrap(text.range(of: "Product link: https://example.com/item"))
        let descriptionRange = try XCTUnwrap(text.range(of: "Long source description."))
        XCTAssertLessThan(linkRange.lowerBound, descriptionRange.lowerBound)
        XCTAssertFalse(text.contains("affiliate link"))
        XCTAssertFalse(text.contains("#GadgetCut"))
    }

    func testDescriptionFallsBackToProductLink() {
        let payload = PickPayload(
            v: 2,
            url: "https://example.com/item",
            title: "Gadget",
            images: [],
            features: [],
            videos: []
        )
        let project = Project(title: "Gadget", products: [Product(source: payload, media: [])], scenes: [])
        let text = ExportExtras.description(project: project, language: .en)

        XCTAssertTrue(text.contains("Price: —"))
        XCTAssertTrue(text.contains("Product link: https://example.com/item"))
        XCTAssertTrue(text.contains("#gadgets"))
    }

    func testRoundupDescriptionListsEveryProductWithRankAndLink() {
        var firstPayload = PickPayload(
            v: 2,
            url: "https://example.com/alpha",
            marketplace: "aliexpress",
            title: "Alpha charger",
            brand: "Alpha",
            priceText: "USD 10",
            images: ["https://example.com/a.jpg"],
            features: [],
            videos: []
        )
        firstPayload.affiliateUrl = "https://affiliate.example.com/alpha"
        let secondPayload = PickPayload(
            v: 2,
            url: "https://example.com/beta",
            marketplace: "amazon",
            title: "Beta cable",
            priceText: "USD 20",
            images: ["https://example.com/b.jpg"],
            features: [],
            videos: []
        )
        let project = Project(
            title: "Top 2 gadgets",
            products: [Product(source: firstPayload, media: []), Product(source: secondPayload, media: [])],
            scenes: []
        )

        let text = ExportExtras.description(project: project, language: .ko, channelName: "Gadget Lab")

        XCTAssertTrue(text.hasPrefix("Top 2 gadgets\n\n"))
        XCTAssertTrue(text.contains("이 영상의 상품"))
        XCTAssertTrue(text.contains("1. Alpha charger — USD 10 · ALIEXPRESS"))
        XCTAssertTrue(text.contains("https://affiliate.example.com/alpha"))
        XCTAssertTrue(text.contains("2. Beta cable — USD 20 · AMAZON"))
        XCTAssertTrue(text.contains("https://example.com/beta"))
        XCTAssertTrue(text.contains("제휴 링크"))
        XCTAssertTrue(text.contains("#GadgetLab"))
        XCTAssertTrue(text.contains("#Alpha"))
        XCTAssertFalse(text.contains("#GadgetCut"))
        XCTAssertFalse(text.contains("#BRAND"))
    }

    func testChannelHashtagIsDerivedFromTheChannelNameOnly() {
        XCTAssertEqual(ExportExtras.channelHashtag("Gadget Lab"), "#GadgetLab")
        XCTAssertEqual(ExportExtras.channelHashtag("테크 리뷰"), "#테크리뷰")
        XCTAssertNil(ExportExtras.channelHashtag("   "))
    }

    func testChapterTimestampUsesYouTubeFormat() {
        XCTAssertEqual(ExportExtras.chapterTimestamp(0), "0:00")
        XCTAssertEqual(ExportExtras.chapterTimestamp(12.4), "0:12")
        XCTAssertEqual(ExportExtras.chapterTimestamp(75), "1:15")
        XCTAssertEqual(ExportExtras.chapterTimestamp(3725), "1:02:05")
    }

    func testRoundupAddsChaptersForThreeProducts() throws {
        let products = (1...3).map { index in
            Product(
                source: PickPayload(
                    v: 2,
                    url: "https://example.com/\(index)",
                    title: "Product \(index)",
                    priceText: "USD \(index * 10)",
                    images: [],
                    features: [],
                    videos: []
                ),
                media: []
            )
        }
        let scenes = products.enumerated().map { index, product in
            Scene(
                productID: product.id,
                kind: index == 0 ? .hook : .feature,
                text: "Scene \(index + 1)",
                keyword: nil,
                mediaID: nil,
                duration: 12
            )
        }
        let project = Project(title: "Top 3 chargers", products: products, scenes: scenes)
        let timeline = TimelineBuilder.build(scenes: scenes)

        let text = ExportExtras.description(
            project: project,
            timeline: timeline,
            language: .ko,
            channelName: "Gadget Lab"
        )

        XCTAssertTrue(text.contains("챕터"))
        XCTAssertTrue(text.contains("0:00 Product 1"))
        XCTAssertTrue(text.contains("0:12 Product 2"))
        XCTAssertTrue(text.contains("0:24 Product 3"))
    }

    func testRoundupFoldsIntroIntoTheFirstProductChapter() throws {
        let products = (1...3).map { index in
            Product(
                source: PickPayload(
                    v: 2,
                    url: "https://example.com/\(index)",
                    title: "Product \(index)",
                    images: [],
                    features: [],
                    videos: []
                ),
                media: []
            )
        }
        var scenes: [Scene] = [
            Scene(productID: nil, kind: .intro, text: "Intro", keyword: nil, mediaID: nil, duration: 2)
        ]
        for (index, product) in products.enumerated() {
            scenes.append(Scene(
                productID: product.id,
                kind: index == 0 ? .hook : .feature,
                text: "Scene \(index + 1)",
                keyword: nil,
                mediaID: nil,
                duration: 12
            ))
        }
        let project = Project(title: "Top 3 chargers", products: products, scenes: scenes)
        let timeline = TimelineBuilder.build(scenes: scenes)

        let text = ExportExtras.description(project: project, timeline: timeline, language: .ko)

        XCTAssertTrue(text.contains("0:00 Product 1"))
        XCTAssertTrue(text.contains("0:14 Product 2"))
        XCTAssertFalse(text.contains("0:00 인트로"))
    }

    func testRoundupSkipsChaptersForTwoProducts() {
        let products = (1...2).map { index in
            Product(
                source: PickPayload(
                    v: 2,
                    url: "https://example.com/\(index)",
                    title: "Product \(index)",
                    images: [],
                    features: [],
                    videos: []
                ),
                media: []
            )
        }
        let scenes = products.enumerated().map { index, product in
            Scene(
                productID: product.id,
                kind: index == 0 ? .hook : .feature,
                text: "Scene \(index + 1)",
                keyword: nil,
                mediaID: nil,
                duration: 20
            )
        }
        let project = Project(title: "Top 2", products: products, scenes: scenes)
        let timeline = TimelineBuilder.build(scenes: scenes)

        let text = ExportExtras.description(project: project, timeline: timeline, language: .ko)

        XCTAssertFalse(text.contains("챕터"))
    }
}