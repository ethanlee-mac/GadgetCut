import XCTest
@testable import GadgetCut

final class RoundupBuilderTests: XCTestCase {
    // MARK: Fixtures

    private func makeProduct(title: String, price: String, brand: String = "BRAND") -> Product {
        PickImportService.makeProduct(from: PickPayload(
            v: 2,
            url: "https://example.com/\(title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "item")",
            marketplace: "aliexpress",
            title: title,
            brand: brand,
            priceText: price,
            images: ["https://example.com/\(title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "item").jpg"],
            features: ["Feature one for \(title)", "Feature two for \(title)"],
            description: "Description for \(title)"
        ))
    }

    private func makePayload(title: String, price: String = "USD 10") -> PickPayload {
        PickPayload(
            v: 2,
            url: "https://example.com/item-\(title)",
            marketplace: "aliexpress",
            title: title,
            priceText: price,
            images: ["https://example.com/\(title).jpg"],
            features: ["Feature one", "Feature two"],
            description: "Description"
        )
    }

    /// Mirrors a local draft: one hook, three features, one price, one CTA.
    private func makeDraft(title: String, featureCount: Int = 3) -> ScriptDraft {
        var scenes: [ScriptSceneDraft] = [
            ScriptSceneDraft(kind: .hook, text: "\(title) hook", visual: "hero", keyword: nil)
        ]
        for index in 0..<featureCount {
            scenes.append(ScriptSceneDraft(
                kind: .feature,
                text: "\(title) feature \(index + 1)",
                visual: "detail",
                keyword: nil
            ))
        }
        scenes.append(ScriptSceneDraft(kind: .price, text: "\(title) price", visual: "price", keyword: nil))
        scenes.append(ScriptSceneDraft(kind: .cta, text: "CTA for \(title)", visual: "cta", keyword: nil))
        return ScriptDraft(
            title: title,
            hook: "\(title) hook",
            scenes: scenes,
            description: "Description",
            titleVariants: nil
        )
    }

    // MARK: Tests

    func testTitleAndSourceUseProductCount() {
        XCTAssertEqual(RoundupBuilder.title(productCount: 3, language: .ko), "가젯 Top 3")
        XCTAssertEqual(RoundupBuilder.title(productCount: 2, language: .en), "Top 2 gadgets")
        XCTAssertEqual(RoundupBuilder.sourceName(productCount: 5, language: .ko), "Top 5 · 파일 이름순")
    }

    func testFeatureBudgetDependsOnProductCount() {
        XCTAssertEqual(RoundupBuilder.featuresPerProduct(for: 2), 3)
        XCTAssertEqual(RoundupBuilder.featuresPerProduct(for: 3), 2)
        XCTAssertEqual(RoundupBuilder.featuresPerProduct(for: 10), 2)
    }

    func testRankedHookPrefixesRankAndRespectsLimit() {
        XCTAssertEqual(RoundupBuilder.rankedHook("이게 $46라고?", rank: 1, language: .ko), "1위, 이게 $46라고?")
        XCTAssertEqual(RoundupBuilder.rankedHook("Only $46?", rank: 2, language: .en), "Number 2, Only $46?")

        let long = String(repeating: "가", count: 100)
        let capped = RoundupBuilder.rankedHook(long, rank: 3, language: .ko)
        XCTAssertTrue(capped.hasPrefix("3위, "))
        XCTAssertLessThanOrEqual(capped.count, 80)
    }

    func testThreeProductsGetRankedHooksAndTwoFeaturesEach() {
        let products = [
            makeProduct(title: "Alpha", price: "USD 10"),
            makeProduct(title: "Beta", price: "USD 20"),
            makeProduct(title: "Gamma", price: "USD 30")
        ]
        let drafts = products.map { makeDraft(title: $0.source.resolvedTitle) }

        let scenes = RoundupBuilder.scenes(products: products, drafts: drafts, language: .ko)

        XCTAssertEqual(scenes.count, 13, "4 scenes per product plus one closing CTA")
        XCTAssertEqual(scenes.filter { $0.kind == .hook }.count, 3)
        XCTAssertEqual(scenes.filter { $0.kind == .feature }.count, 6)
        XCTAssertEqual(scenes.filter { $0.kind == .price }.count, 3)
        XCTAssertEqual(scenes.filter { $0.kind == .cta }.count, 1)

        let hooks = scenes.filter { $0.kind == .hook }.map(\.text)
        XCTAssertTrue(hooks[0].hasPrefix("1위, "))
        XCTAssertTrue(hooks[1].hasPrefix("2위, "))
        XCTAssertTrue(hooks[2].hasPrefix("3위, "))

        for (index, product) in products.enumerated() {
            let own = scenes.filter { $0.productID == product.id }
            XCTAssertEqual(own.count, 4, "product \(index + 1) block")
            XCTAssertEqual(own.filter { $0.kind == .feature }.count, 2)
            XCTAssertTrue(own.allSatisfy { $0.mediaID != nil }, "each scene keeps its own media")
        }

        XCTAssertEqual(scenes.last?.kind, .cta)
        XCTAssertNil(scenes.last?.productID, "the closing CTA belongs to the whole roundup")
        XCTAssertEqual(scenes.last?.text, "CTA for Gamma")
    }

    func testTwoProductsKeepThreeFeaturesEach() {
        let products = [
            makeProduct(title: "Alpha", price: "USD 10"),
            makeProduct(title: "Beta", price: "USD 20")
        ]
        let drafts = products.map { makeDraft(title: $0.source.resolvedTitle) }

        let scenes = RoundupBuilder.scenes(products: products, drafts: drafts, language: .en)

        XCTAssertEqual(scenes.filter { $0.kind == .feature }.count, 6)
        XCTAssertEqual(scenes.filter { $0.kind == .hook }.count, 2)
        XCTAssertEqual(scenes.filter { $0.kind == .cta }.count, 1)
        XCTAssertTrue(scenes[0].text.hasPrefix("Number 1, "))
    }

    func testMissingCTAIsReplacedWithRoundupCTA() {
        let products = [makeProduct(title: "Alpha", price: "USD 10")]
        var draft = makeDraft(title: "Alpha")
        draft.scenes.removeAll { $0.kind == .cta }

        let scenes = RoundupBuilder.scenes(products: products, drafts: [draft], language: .ko)

        XCTAssertEqual(scenes.last?.kind, .cta)
        XCTAssertEqual(scenes.last?.text, L10n.string("roundup.cta", language: .ko))
    }

    func testProjectCarriesEveryProductAndScene() {
        let products = [
            makeProduct(title: "Alpha", price: "USD 10"),
            makeProduct(title: "Beta", price: "USD 20")
        ]
        let drafts = products.map { makeDraft(title: $0.source.resolvedTitle) }

        let project = RoundupBuilder.project(
            products: products,
            drafts: drafts,
            language: .ko,
            stylePresetID: StylePreset.informative.id,
            outputFolder: "/tmp"
        )

        XCTAssertEqual(project.products.count, 2)
        XCTAssertEqual(project.title, "가젯 Top 2")
        XCTAssertEqual(project.stylePresetID, StylePreset.informative.id)
        XCTAssertEqual(project.subtitle.styles.count, 2)
        XCTAssertTrue(project.scenes.allSatisfy { scene in
            if scene.kind == .cta { return scene.productID == nil }
            return scene.productID.map { id in products.contains(where: { $0.id == id }) } ?? false
        })
        XCTAssertEqual(project.outputFolder, "/tmp")
    }

    func testReportPrefixesWarningsAndJoinsBlockingErrors() {
        let valid = makePayload(title: "Alpha")
        var invalid = makePayload(title: "")
        invalid.images = []

        let report = RoundupBuilder.report(payloads: [valid, invalid])

        XCTAssertNotNil(report.blockingError)
        XCTAssertEqual(report.blockingError?.code, "E-MAC-INPUT-0001")
        XCTAssertTrue(report.blockingError?.detail.contains("2. title is empty") == true)
        XCTAssertTrue(report.blockingError?.detail.contains("images[] and videos[] are both empty") == true)
        XCTAssertTrue(report.checks.contains { $0.titleKey == "import.roundup.check" })
        XCTAssertTrue(report.checks.contains { $0.severity == .error && $0.detail.hasPrefix("2. ") })
    }

    func testReportAcceptsValidProductsWithoutBlocking() {
        let report = RoundupBuilder.report(payloads: [
            makePayload(title: "Alpha"),
            makePayload(title: "Beta")
        ])

        XCTAssertNil(report.blockingError)
        XCTAssertEqual(report.blockingCount, 0)
        XCTAssertTrue(report.checks.first?.titleKey == "import.roundup.check")
    }
}