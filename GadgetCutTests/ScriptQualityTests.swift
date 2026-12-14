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

        XCTAssertEqual(beats.map(\.spec), ["46dB", "34시간", ""])
        XCTAssertEqual(beats.map(\.measured), [true, true, false])
        XCTAssertTrue(beats.allSatisfy { !$0.line.contains("续航") })
        XCTAssertEqual(beats.last?.topic, "색상과 패키지 옵션")
    }

    func testUnmeasuredSummaryFactsBecomeTopicBeats() {
        let bullets = [
            "방수 및 내구성 설계 방수 기능을 탑재해 땀이나 간단한 물기에도 안전하며, 운동, 아웃도어, 일상 사용에 적합한 내구성 있는 구성입니다.",
            "다양한 컬러 및 패키지 옵션 블랙, 골든, 화이트 등 다양한 컬러와 케이스, 파우치, 펜 등 다양한 패키지 옵션을 제공해 개인 취향에 맞게 선택 가능합니다.",
            "앱 지원 & 동적 드라이버 전용 앱을 통해 사용자 맞춤 설정이 가능하며 풍부한 저음과 선명한 고음을 구현합니다."
        ]
        let beats = NarrationText.summaryBeats(bullets, limit: 5)

        XCTAssertEqual(beats.count, 3)
        XCTAssertTrue(beats.allSatisfy { !$0.measured })
        XCTAssertEqual(beats[0].topic, "방수 및 내구성 설계")
        XCTAssertEqual(beats[1].topic, "다양한 컬러 및 패키지 옵션")
        XCTAssertEqual(beats[2].topic, "앱 지원 동적 드라이버")

        for beat in beats {
            let spoken = NarrationText.spokenBeat(beat)
            let caption = NarrationText.beatCaption(beat)
            XCTAssertNotEqual(spoken, caption, "caption repeats the narration: \(spoken)")
            XCTAssertNotEqual(spoken, beat.line, "marketplace bullet spoken verbatim: \(spoken)")
            XCTAssertTrue(spoken.contains(beat.topic), "topic missing from narration: \(spoken)")
            XCTAssertTrue(caption.contains(beat.topic), "topic missing from caption: \(caption)")
            XCTAssertLessThanOrEqual(caption.count, NarrationText.captionLimit)
        }
        let spoken = Set(beats.map { NarrationText.spokenBeat($0) })
        XCTAssertEqual(spoken.count, beats.count, "plain facts must not share one template line")
    }

    func testCoverageCountsPlainFactTopics() {
        let input = product(
            features: [],
            description: nil,
            aiSummary: ["최대 46dB 하이브리드 ANC", "34시간 재생", "방수 및 내구성 설계"]
        )
        let covered = draft([
            scene(.hook, "QCY MeloBuds Pro를 꺼내 봤어요", .hook),
            scene(.feature, "46dB ANC라 지하철 소음이 사라져요", .proof),
            scene(.feature, "34시간 재생이라 하루가 짧게 느껴져요", .feature),
            scene(.feature, "물과 땀에 강한 방수 설계예요", .feature),
            scene(.price, "QCY MeloBuds Pro, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])

        let coverage = ScriptQuality.summaryCoverage(draft: covered, product: input)

        XCTAssertEqual(coverage.total, 3)
        XCTAssertEqual(coverage.used, 3, "missing: \(coverage.missing)")
        XCTAssertFalse(ScriptQuality.issues(draft: covered, product: input).contains { $0.kind == .missingSummary })
    }

    func testBeatsAreSentToThePromptPayload() {
        let payload = PromptLibrary.payload(product: product(
            features: [],
            description: nil,
            aiSummary: ["최대 46dB ANC", "34시간 재생", "무선 충전 지원"]
        ))

        let beats = payload["beats"] as? [[String: String]]
        XCTAssertEqual(beats?.compactMap { $0["spec"] }, ["46dB", "34시간", ""])
        XCTAssertEqual(beats?.compactMap { $0["measured"] }, ["true", "true", "false"])
        XCTAssertEqual(beats?.last?["topic"], "무선 충전 지원")
        XCTAssertEqual(beats?.last?["fact"], "무선 충전 지원")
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
            scene(.feature, "무선 충전까지 지원해요", .feature),
            scene(.price, "QCY MeloBuds Pro, $49.99", .price),
            scene(.cta, "설명란 링크에서 확인하세요", .cta)
        ])
        let input = product(features: [], description: nil, aiSummary: summary)

        let skippedIssues = ScriptQuality.issues(draft: skipped, product: input)
        let coveredIssues = ScriptQuality.issues(draft: covered, product: input)

        XCTAssertTrue(skippedIssues.contains { $0.kind == .missingSummary })
        XCTAssertFalse(coveredIssues.contains { $0.kind == .missingSummary })
        XCTAssertEqual(ScriptQuality.summaryCoverage(draft: covered, product: input).used, 3)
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

    @MainActor
    func testLocalDraftGivesPlainFactsTheirOwnScenes() {
        // Water resistance and colours have no number, but they are still facts
        // from the summary: each must become a scene instead of being dropped.
        let summary = [
            "최대 46dB 하이브리드 ANC로 소음을 차단합니다",
            "한 번 충전으로 34시간 재생됩니다",
            "방수 및 내구성 설계 방수 기능을 탑재해 땀이나 물기에도 안전합니다",
            "다양한 컬러 및 패키지 옵션 블랙, 골든, 화이트 등 다양한 컬러를 제공합니다"
        ]
        let input = product(features: [], description: nil, aiSummary: summary)
        let draft = ScriptService().localDraft(product: input, language: .ko)
        let coverage = ScriptQuality.summaryCoverage(draft: draft, product: input)
        let issues = ScriptQuality.issues(draft: draft, product: input)

        XCTAssertEqual(coverage.total, 4)
        XCTAssertEqual(coverage.used, coverage.total, "summary: \(draft.scenes.map(\.text))")
        XCTAssertEqual(coverage.sceneSpread, coverage.total, "one scene per beat: \(draft.scenes.map(\.text))")
        XCTAssertEqual(draft.scenes.count, 4 + 3, "hook + one scene per beat + price + cta")
        XCTAssertFalse(issues.contains { $0.kind == .missingSummary }, "\(issues)")
        XCTAssertFalse(issues.contains { $0.kind == .verbatimFeature }, "\(issues)")

        for scene in draft.scenes where scene.kind == .feature {
            XCTAssertNotEqual(scene.subtitle, scene.text, "caption must not be the spoken line: \(scene.text)")
            XCTAssertFalse(summary.contains(scene.text), "marketplace bullet spoken verbatim: \(scene.text)")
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
        XCTAssertEqual(beats.map(\.topic), ["저지연 게임", "하이브리드 ANC", "재생"])
        XCTAssertEqual(NarrationText.spokenBeat(beats[0]), "핵심은 80ms 저지연 게임입니다")
        XCTAssertEqual(NarrationText.beatCaption(beats[0]), "저지연 게임 · 80ms")
        XCTAssertEqual(NarrationText.spokenBeat(beats[1]), "숫자로 보면 46dB 하이브리드 ANC입니다")
        XCTAssertEqual(NarrationText.spokenBeat(beats[2]), "눈에 띄는 숫자는 34시간 재생입니다")

        for beat in beats {
            let spoken = NarrationText.spokenBeat(beat)
            let caption = NarrationText.beatCaption(beat)
            XCTAssertNotEqual(spoken, caption, "caption repeats the narration: \(spoken)")
            XCTAssertTrue(spoken.contains(beat.spec), "spec missing from narration: \(spoken)")
            XCTAssertTrue(caption.contains(beat.spec), "spec missing from caption: \(caption)")
            XCTAssertFalse(spoken.contains(beat.line), "marketplace bullet spoken verbatim: \(spoken)")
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

    /// One scene per summary fact, plain ones included, with no marketplace
    /// sentence read back word for word. The seven-line QCY summary used to
    /// play "34시간, 재생 시간 충전 케이스 포함 시 최대 34시간 재생이…".
    @MainActor
    func testSevenSummaryFactsBecomeTenScenesWithoutVerbatimCopy() {
        let summary = [
            "QCY MeloBuds Pro ANC 무선 블루투스 이어폰 최대 46dB 하이브리드 ANC 기능으로 외부 소음을 효과적으로 차단하며, 집중력이 필요한 스터디나 오피스 환경에서 탁월한 성능을 발휘합니다.",
            "초장续航 34시간 재생 시간 충전 케이스 포함 시 최대 34시간 재생이 가능해 장시간 사용에도 부담 없으며, 충전 케이스로 빠르게 충전 가능합니다.",
            "블루투스 5.3 & LDAC 고해상도 오디오 블루투스 5.3 기술과 LDAC 코덱을 지원해 고음질 오디오 전송이 가능하며, 생생한 사운드를 경험할 수 있습니다.",
            "6개 마이크 & 듀얼 연결 기능 6개 마이크로 선명한 음성 인식을 제공하며, 듀얼 연결 기능으로 두 기기와 동시에 연결해 편리하게 사용 가능합니다.",
            "방수 및 내구성 설계 방수 기능을 탑재해 땀이나 간단한 물기에도 안전하며, 운동, 아웃도어, 일상 사용에 적합한 내구성 있는 구성입니다.",
            "다양한 컬러 및 패키지 옵션 블랙, 골든, 화이트 등 다양한 컬러와 케이스, 파우치, 펜 등 다양한 패키지 옵션을 제공해 개인 취향에 맞게 선택 가능합니다.",
            "앱 지원 & 동적 드라이버 12mm 전용 앱을 통해 사용자 맞춤 설정이 가능하며, 12mm 동적 드라이버로 풍부한 저음과 선명한 고음을 구현해 Hi-Fi 사운드를 제공합니다."
        ]
        let input = product(features: [], description: nil, aiSummary: summary)
        let draft = ScriptService().localDraft(product: input, language: .ko)
        let beats = NarrationText.summaryBeats(summary, limit: NarrationText.beatLimit)
        let coverage = ScriptQuality.summaryCoverage(draft: draft, product: input)
        let issues = ScriptQuality.issues(draft: draft, product: input)

        XCTAssertEqual(beats.count, 7)
        XCTAssertEqual(beats.filter(\.measured).map(\.spec), ["46dB", "34시간", "12mm"])
        XCTAssertEqual(beats.filter(\.measured).map(\.topic), ["하이브리드 ANC", "재생", "동적 드라이버"])
        XCTAssertEqual(draft.scenes.count, 10, "hook + one scene per fact + price + cta")
        XCTAssertEqual(coverage.used, 7)
        XCTAssertEqual(coverage.sceneSpread, 7, "one scene per summary fact")
        XCTAssertFalse(issues.contains { $0.kind == .missingSummary }, "\(issues)")
        XCTAssertFalse(issues.contains { $0.kind == .verbatimFeature }, "\(issues)")
        XCTAssertFalse(issues.contains { $0.kind == .repeatedOpen }, "\(issues)")

        let featureScenes = draft.scenes.filter { $0.kind == .feature }
        XCTAssertEqual(Set(featureScenes.map(\.text)).count, 7, "each fact gets its own line")
        for scene in featureScenes {
            XCTAssertFalse(summary.contains(scene.text), "marketplace bullet spoken verbatim: \(scene.text)")
            XCTAssertNotEqual(scene.subtitle, scene.text, "caption must not repeat narration")
        }
        // Four plain facts sit next to each other in this summary; they must
        // not all close with "…도 빠지지 않습니다".
        for (first, second) in zip(featureScenes, featureScenes.dropFirst()) {
            XCTAssertNotEqual(
                String(first.text.suffix(6)),
                String(second.text.suffix(6)),
                "neighbouring facts share one template ending"
            )
        }
    }
}
