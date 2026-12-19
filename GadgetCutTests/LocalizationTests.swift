import XCTest
@testable import GadgetCut

final class LocalizationTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // GadgetCutTests
            .deletingLastPathComponent()   // repo root
    }

    private var enURL: URL { repoRoot.appendingPathComponent("GadgetCut/Resources/en.lproj/Localizable.strings") }
    private var koURL: URL { repoRoot.appendingPathComponent("GadgetCut/Resources/ko.lproj/Localizable.strings") }

    func testBothStringFilesParse() {
        guard let en = NSDictionary(contentsOfFile: enURL.path) as? [String: String],
              let ko = NSDictionary(contentsOfFile: koURL.path) as? [String: String] else {
            return XCTFail("Localizable.strings did not parse")
        }
        XCTAssertGreaterThan(en.count, 100)
        XCTAssertGreaterThan(ko.count, 100)
        XCTAssertEqual(en.count, ko.count)
    }

    func testKeySetsMatch() throws {
        let en = try keys(at: enURL)
        let ko = try keys(at: koURL)
        XCTAssertEqual(en.count, ko.count)
        XCTAssertEqual(en.sorted(), ko.sorted())
    }

    func testEveryStaticKeyExists() throws {
        let keys = try keys(at: enURL)
        var used = Set<String>()
        let swiftFiles = try FileManager.default.subpathsOfDirectory(atPath: repoRoot.appendingPathComponent("GadgetCut").path)
            .filter { $0.hasSuffix(".swift") }
        let pattern = try NSRegularExpression(pattern: #"\.t\("([^"]+)"\)"#)
        for relative in swiftFiles {
            let url = repoRoot.appendingPathComponent("GadgetCut").appendingPathComponent(relative)
            let text = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in pattern.matches(in: text, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: text) else { continue }
                used.insert(String(text[keyRange]))
            }
        }
        // Dynamic key families resolved at runtime.
        for key in ["hook", "feature", "price", "cta", "intro", "outro"] {
            used.insert("scene.kind.\(key)")
        }
        for key in ["none", "kenBurns", "punchIn"] {
            used.insert("motion.\(key)")
        }
        for key in ["cut", "crossDissolve", "fade"] {
            used.insert("transition.\(key)")
        }
        for key in ["import", "compose", "finish"] {
            used.insert("step.\(key)")
        }
        for key in ["music.library.note", "music.licenseNote"] {
            used.insert(key)
        }
        for section in ["library", "engine", "dictionary"] {
            used.insert("settings.voice.section.\(section)")
        }
        for layout in SceneLayout.allCases {
            used.insert(layout.localizationKey)
            used.insert(layout.hintKey)
        }
        for layer in ["headline", "price", "label", "frame"] {
            used.insert("thumbnail.studio.layer.\(layer)")
        }
        for style in SFXStyle.allCases {
            used.insert(style.localizationKey)
            used.insert(style.detailKey)
        }
        for preset in StylePreset.all {
            used.insert(preset.nameKey)
            used.insert(preset.detailKey)
            used.insert(preset.sampleKey)
        }
        let missing = used.subtracting(keys).sorted()
        XCTAssertTrue(missing.isEmpty, "Missing localization keys: \(missing.joined(separator: ", "))")
    }

    func testErrorCodesHaveMessages() throws {
        let keys = try keys(at: enURL)
        let errors: [AppError] = [
            .invalidPick, .mediaDownload, .ttsModelMissing, .ttsFailed,
            .llmFailed, .scriptInvalid, .exportFailed, .projectStore, .permission
        ]
        for error in errors {
            XCTAssertTrue(keys.contains(error.messageKey), "Missing message for \(error.code)")
        }
    }

    func testNoDuplicateKeys() throws {
        let pattern = try NSRegularExpression(pattern: #"^\s*"([^"]+)"\s*="#, options: [.anchorsMatchLines])
        for url in [enURL, koURL] {
            let text = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = pattern.matches(in: text, range: range)
            var seen = Set<String>()
            for match in matches {
                guard let keyRange = Range(match.range(at: 1), in: text) else { continue }
                let key = String(text[keyRange])
                XCTAssertTrue(seen.insert(key).inserted, "Duplicate key \(key) in \(url.lastPathComponent)")
            }
        }
    }

    func testEmptyKeyIsNotAnAssertion() {
        XCTAssertEqual(L10n.string("", language: .ko), "")
        XCTAssertEqual(L10n.string("", language: .en), "")
    }

    func testKoreanIsNotEnglishCopy() throws {
        let en = NSDictionary(contentsOfFile: enURL.path) as? [String: String] ?? [:]
        let ko = NSDictionary(contentsOfFile: koURL.path) as? [String: String] ?? [:]
        let identical = en.filter { key, value in
            ko[key] == value && value.count > 12 && key != "common.copy"
        }
        // Some values are legitimately identical (product terms, units, codecs).
        XCTAssertLessThan(Double(identical.count), Double(en.count) * 0.25, "Too many untranslated strings")
    }

    private func keys(at url: URL) throws -> Set<String> {
        let text = try String(contentsOf: url, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"^\s*"([^"]+)"\s*="#, options: [.anchorsMatchLines])
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var result = Set<String>()
        for match in pattern.matches(in: text, range: range) {
            guard let keyRange = Range(match.range(at: 1), in: text) else { continue }
            result.insert(String(text[keyRange]))
        }
        return result
    }
}

// MARK: - Script contract

final class ScriptTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    func testPromptResourcesExist() {
        for name in ["price-punch", "informative", "short-punch"] {
            let url = repoRoot.appendingPathComponent("GadgetCut/Resources/prompts/\(name).md")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing prompt \(name).md")
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            XCTAssertTrue(text.contains("\"scenes\""))
            XCTAssertTrue(text.contains("affiliate disclosure") || text.contains("Affiliate disclosure"))
        }
    }

    func testDecodeDraftAcceptsFenceAndContract() throws {
        let json = """
        ```json
        {
          "title": "46 dollar station",
          "hook": "This is only $46?",
          "scenes": [
            {"kind": "hook", "text": "This is only $46?", "visual": "hero", "keyword": "$46"},
            {"kind": "feature", "text": "140W total output", "visual": "closeup", "keyword": "140W"},
            {"kind": "feature", "text": "Eight ports in one brick", "visual": "detail", "keyword": "Eight"},
            {"kind": "price", "text": "$46 with a 240W cable", "visual": "price", "keyword": "$46"},
            {"kind": "cta", "text": "Link in the description", "visual": "cta", "keyword": "description"}
          ],
          "description": "Text\\n[Affiliate disclosure]\\nMore.",
          "titleVariants": ["a", "b", "c"]
        }
        ```
        """
        let draft = try PromptLibrary.decodeDraft(json)
        XCTAssertEqual(draft.scenes.count, 5)
        XCTAssertEqual(draft.scenes.first?.kind, .hook)
        XCTAssertEqual(draft.titleVariants?.count, 3)
    }

    func testDecodeDraftRejectsTooFewScenes() {
        let json = """
        {"title": "x", "scenes": [
          {"kind": "hook", "text": "a"},
          {"kind": "cta", "text": "b"}
        ]}
        """
        XCTAssertThrowsError(try PromptLibrary.decodeDraft(json)) { error in
            XCTAssertEqual((error as? AppError)?.code, "E-MAC-NET-0002")
        }
    }

    func testDecodeDraftRequiresHook() {
        let json = """
        {"title": "x", "scenes": [
          {"kind": "feature", "text": "a"},
          {"kind": "feature", "text": "b"},
          {"kind": "cta", "text": "c"}
        ]}
        """
        XCTAssertThrowsError(try PromptLibrary.decodeDraft(json))
    }

    @MainActor
    func testLocalDraftIsDeterministicAndLabeled() throws {
        let product = PickImportService.makeProduct(from: PickPayload(
            v: 2,
            title: "ASOMETECH 140W",
            priceText: "USD 46.10",
            images: ["https://example.com/1.jpg"],
            features: ["140W output", "8 ports", "TFT display", "GaN design"],
            description: "A charging station."
        ))
        let service = ScriptService()
        let first = service.localDraft(product: product, language: .en)
        let second = service.localDraft(product: product, language: .en)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.scenes.first?.kind, .hook)
        XCTAssertEqual(first.scenes.last?.kind, .cta)
        XCTAssertTrue(first.scenes.contains { $0.kind == .price })
        XCTAssertFalse(first.scenes.isEmpty)
        // Shopping template: three hook lines, two CTAs, and a proof beat.
        XCTAssertEqual(first.hookVariants?.count, 3)
        XCTAssertEqual(first.ctaVariants?.count, 2)
        XCTAssertEqual(first.scenes.first?.role, .hook)
        XCTAssertEqual(first.scenes.last?.role, .cta)
        XCTAssertTrue(first.scenes.contains { $0.role == .proof })
        XCTAssertEqual(first.scenes.count, 5)
    }

    // MARK: Shopping template variants

    func testDecodeDraftKeepsRolesAndSanitizesVariants() throws {
        let longHook = String(repeating: "a", count: 150)
        let json = """
        {
          "title": "x",
          "hookVariants": [" First hook ", "first hook", "\(longHook)", "Another hook"],
          "ctaVariants": ["", "  "],
          "scenes": [
            {"kind": "hook", "text": "First hook", "role": "hook"},
            {"kind": "feature", "text": "140W output", "role": "feature"},
            {"kind": "feature", "text": "TFT display", "role": "proof"},
            {"kind": "price", "text": "$46", "role": "price"},
            {"kind": "cta", "text": "Link below", "role": "cta"}
          ]
        }
        """
        let draft = try PromptLibrary.decodeDraft(json)
        XCTAssertEqual(draft.scenes[2].role, .proof)
        XCTAssertEqual(draft.hookVariants?.count, 3, "duplicate hooks are dropped")
        XCTAssertEqual(draft.hookVariants?.first, "First hook")
        XCTAssertEqual(draft.hookVariants?[1].count, NarrationText.scriptLimit)
        XCTAssertEqual(draft.ctaVariants, ["Link below"], "empty CTA list falls back to the CTA scene")
    }

    func testApplyingVariantSwapsOnlyHookAndCTA() {
        let hook = Scene(kind: .hook, text: "Hook one", role: .hook, duration: 2.0)
        let price = Scene(kind: .price, text: "$46", role: .price, duration: 2.0)
        let cta = Scene(kind: .cta, text: "CTA one", role: .cta, duration: 2.0)
        var project = Project(title: "Station", products: [], scenes: [hook, price, cta])
        project.variants = VariantSet(
            hooks: ["Hook one", "Hook two", "Hook three"],
            ctas: ["CTA one", "CTA two"]
        )

        let copy = project.applyingVariant(hookIndex: 2, ctaIndex: 1)

        XCTAssertEqual(copy.scenes[0].text, "Hook three")
        XCTAssertEqual(copy.scenes[1].text, "$46")
        XCTAssertEqual(copy.scenes[2].text, "CTA two")
        XCTAssertEqual(copy.scenes[0].duration, copy.scenes[0].estimatedDuration)
        XCTAssertEqual(copy.variants?.selectedHook, 2)
        XCTAssertEqual(copy.variants?.selectedCTA, 1)
        XCTAssertEqual(project.scenes[0].text, "Hook one", "the original project must not mutate")

        let set = project.variants!
        XCTAssertEqual(set.combinations.count, 6)
        XCTAssertEqual(set.label(hookIndex: 0, ctaIndex: 1), "H1C2")
    }

    func testEditingHookSceneUpdatesTheSelectedVariant() {
        let hook = Scene(kind: .hook, text: "Hook one", role: .hook, duration: 2.0)
        let cta = Scene(kind: .cta, text: "CTA one", role: .cta, duration: 2.0)
        var project = Project(title: "Station", products: [], scenes: [hook, cta])
        project.variants = VariantSet(hooks: ["Hook one", "Hook two"], ctas: ["CTA one"])

        project.scenes[0].text = "Hook one, edited"
        project.syncVariantText(for: hook.id)

        XCTAssertEqual(project.variants?.hooks[0], "Hook one, edited")
        XCTAssertEqual(project.variants?.hooks[1], "Hook two")
    }
}
