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

    func testSummaryBeatsKeepMeasuredSpecsAndDropForeignScript() {
        let beats = NarrationText.summaryBeats([
            "최대 46dB 하이브리드 ANC로 소음을 차단합니다",
            "초장续航 34시간 재생 시간",
            "색상과 패키지 옵션을 고르세요"
        ], limit: 5)

        XCTAssertEqual(beats.map(\.spec), ["46dB", "34시간"])
        XCTAssertTrue(beats.allSatisfy { !$0.line.contains("续航") })
        XCTAssertFalse(beats.contains { $0.spec == "색상과" })
    }

    func testBeatsAreSentToThePromptPayload() {
        let payload = PromptLibrary.payload(product: product(
            features: [],
            description: nil,
            aiSummary: ["최대 46dB ANC", "34시간 재생"]
        ))

        let beats = payload["beats"] as? [[String: String]]
        XCTAssertEqual(beats?.compactMap { $0["spec"] }, ["46dB", "34시간"])
    }

    func testDraftThatSkipsSummarySpecsIsFlagged() {
        let summary = ["최대 46dB 하이브리드 ANC", "34시간 재생", "무선 충전 지원"]
        let skipped = draft([
            scene(.hook, "QCY MeloBuds Pro를 꺼내 봤어요", .hook),
            scene(.feature, "34시간 재생이라 하루가 짧게 느껴져요", .feature),
            scene(.price, "QCY MeloBuds Pro, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])
        let covered = draft([
            scene(.hook, "QCY MeloBuds Pro를 꺼내 봤어요", .hook),
            scene(.feature, "46dB ANC라 지하철 소음이 사라져요", .proof),
            scene(.feature, "34시간 재생이라 하루가 짧게 느껴져요", .feature),
            scene(.price, "QCY MeloBuds Pro, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])
        let input = product(features: [], description: nil, aiSummary: summary)

        let skippedIssues = ScriptQuality.issues(draft: skipped, product: input)
        let coveredIssues = ScriptQuality.issues(draft: covered, product: input)

        XCTAssertTrue(skippedIssues.contains { $0.kind == .missingSummary })
        XCTAssertFalse(coveredIssues.contains { $0.kind == .missingSummary })
        XCTAssertEqual(ScriptQuality.summaryCoverage(draft: covered, product: input).used, 2)
    }

    @MainActor
    func testLocalDraftGivesEverySummaryBeatItsOwnScene() {
        // The user complaint: a 7-line aiSummary produced the same five-beat
        // film. Each measured beat must now become its own feature/proof scene,
        // and the summary bullet must not be spoken verbatim.
        let summary = [
            "최대 46dB 하이브리드 ANC로 소음을 차단합니다",
            "한 번 충전으로 34시간 재생됩니다",
            "12mm 드라이버와 LDAC 코덱을 지원합니다",
            "10분 충전으로 2시간 더 재생됩니다",
            "80ms 저지연 게임 모드를 지원합니다"
        ]
        let input = product(features: [], description: nil, aiSummary: summary)
        let draft = ScriptService().localDraft(product: input, language: .ko)
        let coverage = ScriptQuality.summaryCoverage(draft: draft, product: input)
        let issues = ScriptQuality.issues(draft: draft, product: input)

        XCTAssertEqual(coverage.total, 5)
        XCTAssertEqual(coverage.used, coverage.total, "every measured beat must be spoken: \(draft.scenes.map(\.text))")
        XCTAssertEqual(coverage.sceneSpread, coverage.total, "one scene per beat: \(draft.scenes.map(\.text))")
        XCTAssertEqual(draft.scenes.count, 5 + 3, "hook + one scene per beat + price + cta")
        XCTAssertFalse(issues.contains { $0.kind == .missingSummary }, "\(issues)")
        XCTAssertFalse(issues.contains { $0.kind == .verbatimFeature }, "\(issues)")

        for scene in draft.scenes where scene.kind == .feature {
            XCTAssertNotEqual(scene.subtitle, scene.text, "caption must not be the spoken line: \(scene.text)")
        }
    }

    func testSummaryBeatLinesLeadWithTheSpecAndCaptionsDiffer() {
        let beats = NarrationText.summaryBeats([
            "80ms 저지연 게임 모드를 지원합니다",
            "최대 46dB 하이브리드 ANC로 소음을 차단합니다",
            "한 번 충전으로 34시간 재생됩니다"
        ], limit: 5)

        // Milliseconds are a measured spec too; they used to be dropped here.
        XCTAssertEqual(beats.map(\.spec), ["80ms", "46dB", "34시간"])
        XCTAssertEqual(NarrationText.spokenBeat(beats[0]), "80ms 저지연 게임 모드")
        XCTAssertEqual(NarrationText.beatCaption(beats[0]), "저지연 게임 모드 · 80ms")
        XCTAssertEqual(NarrationText.spokenBeat(beats[1]), "46dB, 하이브리드 ANC로 소음을 차단합니다")

        for beat in beats {
            let spoken = NarrationText.spokenBeat(beat)
            let caption = NarrationText.beatCaption(beat)
            XCTAssertNotEqual(spoken, caption, "caption repeats the narration: \(spoken)")
            XCTAssertTrue(spoken.contains(beat.spec), "spec missing from narration: \(spoken)")
            XCTAssertTrue(caption.contains(beat.spec), "spec missing from caption: \(caption)")
            XCTAssertLessThanOrEqual(caption.count, NarrationText.captionLimit)
        }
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
