import XCTest
@testable import GadgetCut

final class ScriptQualityTests: XCTestCase {
    private func product(
        features: [String] = ["780g 무게", "USB-C 65W 충전", "IPX7 방수"],
        description: String? = "가방에 들어가는 크기와 65W 충전을 갖춘 보조배터리입니다.",
        aiSummary: [String] = [],
        price: String = "$49.99",
        title: String = "PocketVolt 65W"
    ) -> Product {
        let payload = PickPayload(
            url: "https://example.com/p",
            marketplace: "Example",
            title: title,
            priceText: price,
            images: [],
            features: features,
            description: description,
            aiSummary: aiSummary
        )
        return Product(source: payload, media: [])
    }

    private func scene(
        _ kind: SceneKind,
        _ text: String,
        _ role: SceneRole? = nil,
        visual: String? = nil
    ) -> ScriptSceneDraft {
        ScriptSceneDraft(kind: kind, text: text, visual: visual, keyword: nil, role: role)
    }

    private func draft(_ scenes: [ScriptSceneDraft]) -> ScriptDraft {
        ScriptDraft(
            title: "PocketVolt 65W",
            hook: scenes.first?.text,
            scenes: scenes,
            hookVariants: ["a", "b", "c"],
            ctaVariants: ["one", "two"]
        )
    }

    func testConcreteDraftPassesEveryCheck() {
        let draft = draft([
            scene(.hook, "14.5인치 터치스크린이 노트북 옆에 붙어요", .hook),
            scene(.feature, "780g이라 가방에 넣어도 어깨가 가벼워요", .feature),
            scene(.feature, "USB-C 65W로 노트북도 충전해요", .proof),
            scene(.price, "PocketVolt 65W, 지금 $49.99예요", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])

        XCTAssertEqual(ScriptQuality.issues(draft: draft, product: product()), [])
    }

    func testAiSummaryFactTokenSatisfiesConcreteDetail() {
        let draft = draft([
            scene(.hook, "PocketVolt 65W를 꺼내 봤어요", .hook),
            scene(.feature, "LDAC 코덱이라 무선에서도 소리가 촘촘해요", .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])
        let withSummary = ScriptQuality.issues(
            draft: draft,
            product: product(features: [], description: nil, aiSummary: ["LDAC 코덱 지원"])
        )
        let withoutSummary = ScriptQuality.issues(
            draft: draft,
            product: product(features: [], description: nil)
        )

        XCTAssertFalse(withSummary.contains { $0.kind == .vagueFeature })
        XCTAssertTrue(withoutSummary.contains { $0.kind == .vagueFeature })
    }

    func testVerbatimAiSummaryBulletIsFlagged() {
        let summary = ["초장기 34시간 재생으로 하루 종일 사용"]
        let draft = draft([
            scene(.hook, "PocketVolt 65W를 꺼내 봤어요", .hook),
            scene(.feature, summary[0], .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])

        let issues = ScriptQuality.issues(
            draft: draft,
            product: product(features: [], description: nil, aiSummary: summary)
        )
        XCTAssertTrue(issues.contains { $0.sceneIndex == 1 && $0.kind == .verbatimFeature })
    }

    func testFillerAdjectivesAreFlagged() {
        let draft = draft([
            scene(.hook, "이 제품은 정말 뛰어난 선택이에요", .hook),
            scene(.feature, "780g이라 가볍습니다", .feature),
            scene(.price, "$49.99입니다", .price),
            scene(.cta, "링크를 확인하세요", .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertTrue(issues.contains { $0.sceneIndex == 0 && $0.kind == .filler })
    }

    func testVagueFeatureWithoutFactsIsFlagged() {
        let draft = draft([
            scene(.hook, "$49.99 for PocketVolt", .hook),
            scene(.feature, "일상이 더 편해집니다", .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, "설명란 링크", .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertTrue(issues.contains { $0.sceneIndex == 1 && $0.kind == .vagueFeature })
    }

    func testVerbatimFeatureLineIsFlagged() {
        let draft = draft([
            scene(.hook, "$49.99 for PocketVolt", .hook),
            scene(.feature, "USB-C 65W 충전", .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, "설명란 링크", .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertTrue(issues.contains { $0.sceneIndex == 1 && $0.kind == .verbatimFeature })
    }

    func testRepeatedOpeningAndLongLineAreFlagged() {
        let long = String(repeating: "가", count: 141)
        let draft = draft([
            scene(.hook, "이 제품 65W 충전", .hook),
            scene(.feature, "이 제품 780g 무게", .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, long, .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertTrue(issues.contains { $0.sceneIndex == 1 && $0.kind == .repeatedOpen })
        XCTAssertTrue(issues.contains { $0.sceneIndex == 3 && $0.kind == .tooLong })
    }

    func testMissingPriceAndCTAReportedOnce() {
        let draft = draft([
            scene(.hook, "$49.99 for PocketVolt", .hook),
            scene(.feature, "780g이라 가볍습니다", .feature)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertEqual(issues.filter { $0.kind == .missingBeat }.count, 2)
    }

    func testPriceInHookAndDealWordingAreFlagged() {
        let draft = draft([
            scene(.hook, "$49.99에 이만한 충전기 없어요", .hook),
            scene(.feature, "780g이라 가볍습니다", .feature),
            scene(.price, "PocketVolt 65W, $49.99예요", .price),
            scene(.cta, "가성비 좋은 선택이에요", .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertTrue(issues.contains { $0.sceneIndex == 0 && $0.kind == .priceHype })
        XCTAssertTrue(issues.contains { $0.sceneIndex == 3 && $0.kind == .priceHype })
    }

    func testPriceSceneItselfIsNotPriceHype() {
        let draft = draft([
            scene(.hook, "14.5인치 터치스크린이 노트북 옆에 붙어요", .hook),
            scene(.feature, "780g이라 가볍습니다", .feature),
            scene(.price, "PocketVolt 65W, $49.99예요", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])

        let issues = ScriptQuality.issues(draft: draft, product: product())
        XCTAssertFalse(issues.contains { $0.kind == .priceHype })
    }

    func testRepairMessageCarriesIssueAndProductFacts() {
        let rejected = draft([
            scene(.hook, "$49.99 for PocketVolt", .hook),
            scene(.feature, "일상이 더 편해집니다", .feature),
            scene(.price, "PocketVolt, $49.99", .price),
            scene(.cta, "설명란 링크", .cta)
        ])
        let issues = ScriptQuality.issues(draft: rejected, product: product())

        let message = PromptLibrary.repairMessage(
            product: product(),
            draft: rejected,
            issues: issues,
            language: .ko
        )

        XCTAssertTrue(message.contains("scene 2"))
        XCTAssertTrue(message.contains("vagueFeature"))
        XCTAssertTrue(message.contains("PocketVolt 65W"))
        XCTAssertTrue(message.contains("USB-C 65W"))
        XCTAssertTrue(message.contains("Rejected draft"))
    }
}
