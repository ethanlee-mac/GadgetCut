import XCTest
@testable import GadgetCut

final class ProductPageExtractorTests: XCTestCase {
    private func page(_ body: String) -> String {
        """
        <!DOCTYPE html><html><head>
        <title>Fallback title</title>
        \(body)
        </head><body></body></html>
        """
    }

    func testReadsJSONLDProduct() {
        let html = page("""
        <script type="application/ld+json">
        {
          "@context": "https://schema.org",
          "@type": "Product",
          "name": "140W 충전 스테이션",
          "description": "PD3.1 고속 충전 지원",
          "brand": { "@type": "Brand", "name": "ASOMETECH" },
          "image": ["https://cdn.example.com/a.jpg", "https://cdn.example.com/b.jpg"],
          "offers": { "@type": "Offer", "price": "46.10", "priceCurrency": "USD" }
        }
        </script>
        """)

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://www.aliexpress.com/item/123.html")

        XCTAssertEqual(extracted.title, "140W 충전 스테이션")
        XCTAssertEqual(extracted.brand, "ASOMETECH")
        XCTAssertEqual(extracted.priceText, "46.10 USD")
        XCTAssertEqual(extracted.description, "PD3.1 고속 충전 지원")
        XCTAssertEqual(extracted.images, ["https://cdn.example.com/a.jpg", "https://cdn.example.com/b.jpg"])
        XCTAssertEqual(extracted.marketplace, "ALIEXPRESS")
        XCTAssertTrue(extracted.isUsable)
    }

    func testFallsBackToOpenGraphAndPageTitle() {
        let html = page("""
        <meta property="og:title" content="무선 마우스">
        <meta property="og:image" content="https://cdn.example.com/hero.jpg">
        <meta property="og:description" content="2.4G 무선 마우스">
        <meta property="product:price:amount" content="19.99">
        """)

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://shop.example.com/mouse")

        XCTAssertEqual(extracted.title, "무선 마우스")
        XCTAssertEqual(extracted.priceText, "19.99")
        XCTAssertEqual(extracted.description, "2.4G 무선 마우스")
        XCTAssertEqual(extracted.images, ["https://cdn.example.com/hero.jpg"])
    }

    func testUsesPageTitleWhenNoMetadataIsPresent() {
        let html = page("")
        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x")
        XCTAssertEqual(extracted.title, "Fallback title")
    }

    func testSkipsSmallImagesAndKeepsLargeOnes() {
        let html = page("")
        let images = [
            ProductPageExtractor.CandidateImage(url: "https://cdn.example.com/small.jpg", width: 220),
            ProductPageExtractor.CandidateImage(url: "https://cdn.example.com/large.jpg", width: 1200)
        ]

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x", images: images)

        XCTAssertEqual(extracted.images, ["https://cdn.example.com/large.jpg"])
    }

    func testKeepsUnknownWidthImages() {
        let html = page("")
        let images = [ProductPageExtractor.CandidateImage(url: "https://cdn.example.com/unknown.jpg", width: 0)]

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x", images: images)

        XCTAssertEqual(extracted.images, ["https://cdn.example.com/unknown.jpg"])
    }

    /// The same image path is often reported at several rendered widths. The
    /// widest report decides, so a thumbnail rung cannot discard the hero shot.
    func testUsesWidestReportForRepeatedImagePath() {
        let html = page("")
        let images = [
            ProductPageExtractor.CandidateImage(url: "https://cdn.example.com/photo.jpg?w=220", width: 220),
            ProductPageExtractor.CandidateImage(url: "https://cdn.example.com/photo.jpg?w=1400", width: 1400)
        ]

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x", images: images)

        XCTAssertEqual(extracted.images, ["https://cdn.example.com/photo.jpg?w=220"])
    }

    func testResolvesRelativeImagePaths() {
        let html = page("""
        <meta property="og:image" content="/images/hero.png">
        """)

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/shop/item")

        XCTAssertEqual(extracted.images, ["https://example.com/images/hero.png"])
    }

    func testCollectsMp4VideosOnly() {
        let html = page("")
        let videos = [
            "https://cdn.example.com/clip.mp4",
            "https://cdn.example.com/stream.m3u8",
            "https://cdn.example.com/loop.mp4?token=1"
        ]

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x", videos: videos)

        XCTAssertEqual(extracted.videos, ["https://cdn.example.com/clip.mp4", "https://cdn.example.com/loop.mp4?token=1"])
    }

    func testFindsPriceInVisibleText() {
        let html = page("<p>Special price $32.50 today</p>")

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://example.com/x")

        XCTAssertEqual(extracted.priceText, "32.50 USD")
    }

    func testBuildsPickPayload() {
        let html = page("""
        <script type="application/ld+json">
        { "@type": "Product", "name": "충전 스테이션", "image": ["https://cdn.example.com/a.jpg"],
          "offers": { "price": 46.10, "priceCurrency": "USD" } }
        </script>
        """)

        let extracted = ProductPageExtractor.parse(html: html, pageURL: "https://shop.example.com/item")
        let payload = ProductPageExtractor.payload(from: extracted)

        XCTAssertEqual(payload.v, 2)
        XCTAssertEqual(payload.title, "충전 스테이션")
        XCTAssertEqual(payload.marketplace, "EXAMPLE")
        XCTAssertEqual(payload.images, ["https://cdn.example.com/a.jpg"])
        XCTAssertEqual(payload.url, "https://shop.example.com/item")
    }

    func testMarketplaceLabelForKnownHosts() {
        XCTAssertEqual(ProductPageExtractor.marketplaceLabel(for: "https://www.aliexpress.com/item/1.html"), "ALIEXPRESS")
        XCTAssertEqual(ProductPageExtractor.marketplaceLabel(for: "https://www.amazon.co.jp/dp/B0ABC"), "AMAZON")
        XCTAssertEqual(ProductPageExtractor.marketplaceLabel(for: "https://my-shop.io/item"), "MY-SHOP")
        XCTAssertEqual(ProductPageExtractor.marketplaceLabel(for: "not a url"), "")
    }
}
