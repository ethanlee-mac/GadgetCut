import XCTest
@testable import GadgetCut

// gadgetcut_plan shorts_plan import bridge tests.
// Change: adds fixture, validation-gate, mapping, detection, review and AppModel bridge coverage.
// Impact: fixtures GadgetcutPlan/shorts_plan.json + GMKtec K12.json + plan_check.md; rules docs/plans/PLAN_gadgetcut_plan_shorts_plan_import.md §4, docs/REFERENCE_shorts_plan_import.md; exception PickImportService.swift untouched and existing E-MAC-* tests unchanged.
// NEXT: run xcodegen generate + xcodebuild test and fix compile/test failures.

@MainActor
final class ShortsPlanImportTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutShortsPlan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    // MARK: - Fixture helpers

    private static let gadgetcutFolder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/GadgetcutPlan", isDirectory: true)

    private func fixtureURL(_ name: String) -> URL {
        Self.gadgetcutFolder.appendingPathComponent(name)
    }

    private func fixtureData(_ name: String) throws -> Data {
        try Data(contentsOf: fixtureURL(name))
    }

    private func fixtureText(_ name: String) throws -> String {
        try String(contentsOf: fixtureURL(name), encoding: .utf8)
    }

    private func loadPlan() throws -> ShortsPlanPayload {
        try ShortsPlanImportService.decode(fixtureData("shorts_plan.json"))
    }

    private func loadPick() throws -> PickPayload {
        try PickImportService.decode(text: fixtureText("GMKtec K12.json"))
    }

    private func makeModel() -> AppModel {
        let suffix = UUID().uuidString
        let autosave = tempDir.appendingPathComponent("autosave-\(suffix)", isDirectory: true)
        let library = ProjectLibrary(root: tempDir.appendingPathComponent("library-\(suffix)", isDirectory: true))
        return AppModel(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore(directory: autosave),
            library: library
        )
    }

    @discardableResult
    private func write(_ text: String, to relative: String) throws -> URL {
        let url = tempDir.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
        return url
    }

    @discardableResult
    private func write(_ data: Data, to relative: String) throws -> URL {
        let url = tempDir.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url)
        return url
    }

    private func makeScene(
        id: Int? = 1,
        beat: String? = nil,
        kind: String? = nil,
        role: String? = nil,
        layout: String? = nil,
        text: String = "A compact gadget for the desk.",
        subtitle: String? = nil,
        keyword: String? = nil,
        visual: String? = nil,
        mediaHint: String? = nil,
        sourceRef: String? = nil,
        durationHint: Double? = nil
    ) -> ShortsPlanScene {
        ShortsPlanScene(
            id: id,
            beat: beat,
            kind: kind,
            role: role,
            layout: layout,
            text: text,
            subtitle: subtitle,
            keyword: keyword,
            visual: visual,
            mediaHint: mediaHint,
            sourceRef: sourceRef,
            durationHint: durationHint
        )
    }

    private func makePlan(
        schema: String? = ShortsPlanImportService.schemaValue,
        mode: String? = ShortsPlanImportService.supportedMode,
        promise: String? = nil,
        title: String? = "Test Product",
        product: ShortsPlanProduct? = nil,
        scenes: [ShortsPlanScene]? = nil,
        hooks: [String]? = nil,
        ctas: [String]? = nil,
        thumbnailCopy: [String]? = nil,
        descriptionPoints: [String]? = nil
    ) -> ShortsPlanPayload {
        ShortsPlanPayload(
            schema: schema,
            mode: mode,
            promise: promise,
            title: title,
            product: product,
            scenes: scenes ?? [makeScene(id: 1, kind: "price", role: "price")],
            hooks: hooks,
            ctas: ctas,
            thumbnailCopy: thumbnailCopy,
            descriptionPoints: descriptionPoints
        )
    }

    private func cleanPlan(
        title: String = "Test Product",
        product: ShortsPlanProduct? = nil,
        scenes: [ShortsPlanScene]? = nil,
        hooks: [String]? = nil,
        ctas: [String]? = nil,
        thumbnailCopy: [String]? = nil,
        descriptionPoints: [String]? = nil
    ) -> ShortsPlanPayload {
        makePlan(
            title: title,
            product: product,
            scenes: scenes ?? [makeScene(id: 1, kind: "price", role: "price")],
            hooks: hooks,
            ctas: ctas,
            thumbnailCopy: thumbnailCopy,
            descriptionPoints: descriptionPoints
        )
    }

    private func makePickData(
        title: String = "Test Product",
        priceText: String? = "US $99.00",
        aiSummary: [String] = [],
        images: [String] = [],
        videos: [String] = [],
        features: [String] = ["Feature one", "Feature two"]
    ) throws -> Data {
        var object: [String: Any] = [
            "v": 2,
            "url": "https://example.com/item",
            "originalUrl": "https://example.com/item",
            "marketplace": "aliexpress",
            "title": title,
            "brand": "TestBrand",
            "currency": "USD",
            "images": images,
            "features": features,
            "videos": videos,
            "description": "A compact desk gadget.",
            "aiSummary": aiSummary,
            "hasVideoTag": !videos.isEmpty,
            "rating": "4.8",
            "error": ""
        ]
        if let priceText {
            object["priceText"] = priceText
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func makePick(
        title: String = "Test Product",
        priceText: String? = "US $99.00",
        aiSummary: [String] = [],
        images: [String] = [],
        videos: [String] = [],
        features: [String] = ["Feature one", "Feature two"]
    ) throws -> PickPayload {
        let data = try makePickData(
            title: title,
            priceText: priceText,
            aiSummary: aiSummary,
            images: images,
            videos: videos,
            features: features
        )
        return try PickImportService.decode(data)
    }

    private func assertPlanInvalid(
        _ error: AppError?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(error?.code, "E-IMP-PLAN-0001", file: file, line: line)
        XCTAssertEqual(error?.messageKey, "error.imp.plan.invalid", file: file, line: line)
        XCTAssertTrue(error?.category == .input, file: file, line: line)
    }

    // MARK: - Fixture: GMKtec K12 plan + Pick

    func testGMKtecFixtureDecodesValidatesAndMaps() throws {
        let plan = try loadPlan()
        let pick = try loadPick()

        XCTAssertEqual(plan.schema, ShortsPlanImportService.schemaValue)
        XCTAssertEqual(plan.mode, "product")
        XCTAssertEqual(plan.scenes.count, 10)
        XCTAssertEqual(plan.scenes.compactMap(\.id), Array(1...10))
        XCTAssertEqual(plan.hooks?.count, 3)
        XCTAssertEqual(plan.ctas?.count, 2)
        XCTAssertEqual(plan.thumbnailCopy?.count, 3)
        XCTAssertEqual(plan.descriptionPoints?.count, 4)
        XCTAssertEqual(pick.aiSummary.count, 7)
        XCTAssertEqual(pick.title, plan.product?.name)

        let report = ShortsPlanImportService.validate(plan, pick: pick)
        XCTAssertNil(report.blockingError)
        XCTAssertEqual(report.blockingCount, 0)
        XCTAssertEqual(report.warningCount, 0)
        XCTAssertEqual(report.score, 100)
        XCTAssertTrue(report.checks.contains { $0.severity == .ok && $0.titleKey == "import.check.plan.schema" })
        XCTAssertTrue(report.checks.contains { $0.severity == .ok && $0.titleKey == "import.check.plan.mode" })
        XCTAssertTrue(report.checks.contains {
            $0.severity == .ok && $0.titleKey == "import.check.plan.scenes"
                && $0.detail == "10 scenes · 10 media hints matched"
        })

        let review = try fixtureText("plan_check.md")
        let project = ShortsPlanImportService.makeProject(from: plan, pick: pick, reviewText: review)

        XCTAssertEqual(project.title, plan.title)
        XCTAssertEqual(project.scenes.count, 10)
        XCTAssertEqual(project.planSchema, ShortsPlanImportService.schemaValue)
        XCTAssertEqual(project.planPickRef, plan.product?.pickRef)
        XCTAssertEqual(project.planProductName, plan.product?.name)
        XCTAssertEqual(project.promise, plan.promise)
        XCTAssertEqual(project.planHooks, plan.hooks)
        XCTAssertEqual(project.planCTAs, plan.ctas)
        XCTAssertEqual(project.thumbnailCopy, plan.thumbnailCopy)
        XCTAssertEqual(project.descriptionPoints, plan.descriptionPoints)
        XCTAssertEqual(project.planReviewText, review)
        XCTAssertEqual(project.variants?.hooks, plan.hooks)
        XCTAssertEqual(project.variants?.ctas, plan.ctas)
        XCTAssertNil(project.descriptionDraftPoints)
        XCTAssertNil(project.thumbnailDesigns)
        XCTAssertEqual(project.totalDuration, 37, accuracy: 0.001)

        XCTAssertEqual(project.products.first?.media.filter { $0.kind == .image }.count, 7)
        XCTAssertEqual(project.products.first?.media.filter { $0.kind == .video }.count, 1)

        // Scene 1: hook / video[0] / no layout.
        XCTAssertEqual(project.scenes[0].kind, .hook)
        XCTAssertEqual(project.scenes[0].role, .hook)
        XCTAssertEqual(project.scenes[0].layout, nil)
        XCTAssertEqual(project.scenes[0].text, plan.scenes[0].text)
        XCTAssertEqual(project.scenes[0].subtitle, plan.scenes[0].subtitle)
        XCTAssertNotNil(project.scenes[0].mediaID)
        XCTAssertEqual(project.scenes[0].durationHint, 3)
        XCTAssertEqual(project.scenes[0].duration, 3, accuracy: 0.001)

        // Scenes 2-3: specCard layout mapped, images[0..1].
        XCTAssertEqual(project.scenes[1].kind, .feature)
        XCTAssertEqual(project.scenes[1].role, .proof)
        XCTAssertEqual(project.scenes[1].layout, .specCard)
        XCTAssertEqual(project.scenes[2].layout, .specCard)
        XCTAssertEqual(project.scenes[7].layout, nil)

        // Scene 9: statHighlight mapped.
        XCTAssertEqual(project.scenes[8].kind, .price)
        XCTAssertEqual(project.scenes[8].role, .price)
        XCTAssertEqual(project.scenes[8].layout, .statHighlight)
        XCTAssertEqual(project.scenes[8].sourceRef, "pick.priceText")

        // Scene 10: CTA / video[0] loops to the first scene's media.
        XCTAssertEqual(project.scenes[9].kind, .cta)
        XCTAssertEqual(project.scenes[9].role, .cta)
        XCTAssertNotNil(project.scenes[9].mediaID)
        XCTAssertEqual(project.scenes[9].mediaID, project.scenes[0].mediaID)
        XCTAssertEqual(project.scenes[1].mediaID, project.scenes[8].mediaID)

        XCTAssertEqual(project.scenes.map(\.beat), plan.scenes.map(\.beat))
        XCTAssertEqual(project.scenes.map(\.visual), plan.scenes.map(\.visual))
        XCTAssertEqual(project.scenes.map(\.sourceRef), plan.scenes.map(\.sourceRef))
        XCTAssertEqual(project.scenes.map(\.planMediaHint), plan.scenes.map(\.mediaHint))
        XCTAssertEqual(project.scenes.map(\.planKind), plan.scenes.map(\.kind))
        XCTAssertEqual(project.scenes.map(\.planRole), plan.scenes.map(\.role))
        XCTAssertEqual(project.scenes.map(\.planLayout), plan.scenes.map(\.layout))
    }

    // MARK: - Minimal acceptance and decode/schema/mode errors

    func testMinimalPlanAcceptsSchemaAndScenesOnlyWithUnknownFieldsIgnored() throws {
        let json = """
        {
          "schema": "gadgetcut.shorts_plan.v1",
          "unknownTopLevel": { "nested": true },
          "scenes": [
            {
              "text": "A simple desk gadget.",
              "unknownSceneField": 42
            }
          ]
        }
        """
        let plan = try ShortsPlanImportService.decode(text: json)
        XCTAssertNil(plan.mode)
        XCTAssertEqual(plan.scenes.count, 1)
        XCTAssertEqual(plan.scenes[0].text, "A simple desk gadget.")

        let report = ShortsPlanImportService.validate(plan)
        XCTAssertNil(report.blockingError)
        XCTAssertTrue(report.checks.contains {
            $0.severity == .warning && $0.titleKey == "import.check.plan.gate.price"
        })
        XCTAssertTrue(report.checks.contains {
            $0.severity == .ok && $0.titleKey == "import.check.plan.gate.ids"
        })
        XCTAssertTrue(report.checks.contains {
            $0.severity == .ok && $0.titleKey == "import.check.plan.scenes" && $0.detail == "1 scenes"
        })
        XCTAssertFalse(report.checks.contains { $0.titleKey == "import.check.plan.mode" })

        let project = ShortsPlanImportService.makeProject(from: plan)
        XCTAssertEqual(project.scenes.count, 1)
        XCTAssertEqual(project.scenes[0].text, "A simple desk gadget.")
        XCTAssertNil(project.scenes[0].mediaID)
        XCTAssertNil(project.products.first?.media.first)
        XCTAssertEqual(project.products.first?.media.count, 0)
        XCTAssertNil(project.planPickRef)
        XCTAssertNil(project.planReviewText)
        XCTAssertEqual(project.scenes[0].duration, project.scenes[0].estimatedDuration, accuracy: 0.001)
    }

    func testEmptyModeIsToleratedAndNonProductModeBlocks() {
        var emptyMode = cleanPlan()
        emptyMode.mode = "   "
        let emptyReport = ShortsPlanImportService.validate(emptyMode)
        XCTAssertNil(emptyReport.blockingError)
        XCTAssertFalse(emptyReport.checks.contains { $0.titleKey == "import.check.plan.mode" })

        var badMode = cleanPlan()
        badMode.mode = "roundup"
        let badReport = ShortsPlanImportService.validate(badMode)
        assertPlanInvalid(badReport.blockingError)
        XCTAssertTrue(badReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.mode"
        })
    }

    func testDecodeFailuresUsePlanInvalidError() throws {
        XCTAssertThrowsError(try ShortsPlanImportService.decode(text: "{not json")) { error in
            self.assertPlanInvalid(error as? AppError)
        }
        XCTAssertThrowsError(try ShortsPlanImportService.decode(text: "[1, 2, 3]")) { error in
            self.assertPlanInvalid(error as? AppError)
        }
    }

    func testMissingOrWrongSchemaBlocksWithPlanInvalid() {
        var missing = cleanPlan()
        missing.schema = nil
        let missingReport = ShortsPlanImportService.validate(missing)
        assertPlanInvalid(missingReport.blockingError)
        XCTAssertTrue(missingReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.schema"
        })

        var wrong = cleanPlan()
        wrong.schema = "other.schema.v2"
        let wrongReport = ShortsPlanImportService.validate(wrong)
        assertPlanInvalid(wrongReport.blockingError)
        XCTAssertEqual(wrongReport.blockingCount, 1)
        XCTAssertEqual(wrongReport.score, 0)
    }

    func testEmptyScenesAndEmptySceneText() {
        let empty = makePlan(scenes: [])
        let emptyReport = ShortsPlanImportService.validate(empty)
        XCTAssertEqual(emptyReport.blockingError?.code, "E-IMP-PLAN-0002")
        XCTAssertEqual(emptyReport.blockingError?.messageKey, "error.imp.plan.empty")
        XCTAssertTrue(emptyReport.blockingError?.category == .input)
        XCTAssertTrue(emptyReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.scenes"
        })
        XCTAssertFalse(emptyReport.checks.contains { $0.titleKey == "import.check.plan.scenes" && $0.severity == .ok })

        let emptyText = makePlan(scenes: [makeScene(id: 1, kind: "price", role: "price", text: "   ")])
        let emptyTextReport = ShortsPlanImportService.validate(emptyText)
        assertPlanInvalid(emptyTextReport.blockingError)
        XCTAssertTrue(emptyTextReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.sceneText"
        })
    }

    // MARK: - Gates

    func testGateIDsMustBeContiguousAndUnique() {
        let gap = makePlan(scenes: [
            makeScene(id: 1, kind: "price", role: "price"),
            makeScene(id: 3, kind: "cta", role: "cta")
        ])
        let gapReport = ShortsPlanImportService.validate(gap)
        assertPlanInvalid(gapReport.blockingError)
        XCTAssertTrue(gapReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.gate.ids"
        })
        XCTAssertFalse(gapReport.checks.contains {
            $0.severity == .ok && $0.titleKey == "import.check.plan.gate.ids"
        })

        let duplicate = makePlan(scenes: [
            makeScene(id: 1, kind: "price", role: "price"),
            makeScene(id: 1, kind: "cta", role: "cta")
        ])
        let duplicateReport = ShortsPlanImportService.validate(duplicate)
        assertPlanInvalid(duplicateReport.blockingError)
        XCTAssertTrue(duplicateReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.gate.ids"
                && $0.detail.contains("duplicate")
        })
    }

    func testGateSourceRefPatternAndExistenceBlock() throws {
        let pick = try makePick(features: ["Ports"])

        let badPattern = makePlan(scenes: [
            makeScene(id: 1, kind: "price", role: "price", sourceRef: "not.a.ref")
        ])
        let badPatternReport = ShortsPlanImportService.validate(badPattern, pick: pick)
        assertPlanInvalid(badPatternReport.blockingError)
        XCTAssertTrue(badPatternReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.gate.sourceRef"
                && $0.detail.contains("does not match")
        })

        let missingPickField = makePlan(scenes: [
            makeScene(id: 1, kind: "price", role: "price", sourceRef: "pick.notAField")
        ])
        let missingPickReport = ShortsPlanImportService.validate(missingPickField, pick: pick)
        assertPlanInvalid(missingPickReport.blockingError)
        XCTAssertTrue(missingPickReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.gate.sourceRef"
                && $0.detail.contains("not found in Pick JSON")
        })

        let missingScene = makePlan(scenes: [
            makeScene(id: 1, kind: "price", role: "price", sourceRef: "scene.9")
        ])
        let missingSceneReport = ShortsPlanImportService.validate(missingScene, pick: pick)
        assertPlanInvalid(missingSceneReport.blockingError)
        XCTAssertTrue(missingSceneReport.checks.contains {
            $0.severity == .error && $0.titleKey == "import.check.plan.gate.sourceRef"
                && $0.detail.contains("scene.9 does not exist")
        })
    }

    func testWarningsDoNotBlockAndCoverAllGates() throws {
        let pick = try makePick(
            title: "Pick title",
            aiSummary: ["One", "Two", "Three"],
            images: ["https://example.com/a.jpg"],
            features: ["Feature"]
        )
        let plan = makePlan(
            product: ShortsPlanProduct(name: "Different product name"),
            scenes: [
                makeScene(id: 1, beat: "proof", kind: "hook", role: "hook", text: "It has 2 ports and 3 fans.", durationHint: 61),
                makeScene(id: 2, beat: "hook", kind: "cta", role: "cta", mediaHint: "pick.images[9]", durationHint: 61)
            ]
        )
        let report = ShortsPlanImportService.validate(plan, pick: pick)
        XCTAssertNil(report.blockingError)
        XCTAssertEqual(report.blockingCount, 0)
        XCTAssertGreaterThanOrEqual(report.warningCount, 5)
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.price" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.beat" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.name" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.proof" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.numeric" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.mediaHint" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.duration" })
        XCTAssertFalse(report.checks.contains { $0.severity == .error })
    }

    // MARK: - Unknown values fall back

    func testUnknownKindRoleLayoutAndMediaHintFallBack() throws {
        let pick = try makePick(images: ["https://example.com/a.jpg"])
        let plan = makePlan(scenes: [
            makeScene(
                id: 1,
                kind: "mysteryKind",
                role: "mysteryRole",
                layout: "mysteryLayout",
                mediaHint: "pick.images[3]"
            )
        ])
        let report = ShortsPlanImportService.validate(plan, pick: pick)
        XCTAssertNil(report.blockingError)
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.kind" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.role" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.layout" })
        XCTAssertTrue(report.checks.contains { $0.severity == .warning && $0.titleKey == "import.check.plan.gate.mediaHint" })

        let project = ShortsPlanImportService.makeProject(from: plan, pick: pick)
        XCTAssertEqual(project.scenes[0].kind, .feature)
        XCTAssertNil(project.scenes[0].role)
        XCTAssertNil(project.scenes[0].layout)
        XCTAssertNil(project.scenes[0].mediaID)
        XCTAssertEqual(project.scenes[0].planKind, "mysteryKind")
        XCTAssertEqual(project.scenes[0].planRole, "mysteryRole")
        XCTAssertEqual(project.scenes[0].planLayout, "mysteryLayout")
        XCTAssertEqual(project.scenes[0].planMediaHint, "pick.images[3]")
    }

    // MARK: - Pick ref resolution

    func testResolvePickURLSupportsRelativeAbsoluteFileAndRejectsRemote() throws {
        let folder = tempDir.appendingPathComponent("plan-folder", isDirectory: true)
        let pickURL = try write("{}", to: "plan-folder/pick.json")
        XCTAssertEqual(
            ShortsPlanImportService.resolvePickURL("pick.json", relativeTo: folder)?.standardizedFileURL,
            pickURL.standardizedFileURL
        )
        XCTAssertEqual(
            ShortsPlanImportService.resolvePickURL(pickURL.path, relativeTo: folder)?.standardizedFileURL,
            pickURL.standardizedFileURL
        )
        XCTAssertEqual(
            ShortsPlanImportService.resolvePickURL("file://\(pickURL.path)", relativeTo: folder)?.standardizedFileURL,
            pickURL.standardizedFileURL
        )
        XCTAssertNil(ShortsPlanImportService.resolvePickURL("https://example.com/pick.json", relativeTo: folder))
        XCTAssertNil(ShortsPlanImportService.resolvePickURL("missing.json", relativeTo: folder))
        XCTAssertNil(ShortsPlanImportService.resolvePickURL("   ", relativeTo: folder))
    }

    // MARK: - Review files and detection

    func testReviewFilePrefersPlanCheckAndPreservesRawText() throws {
        let folder = tempDir.appendingPathComponent("review-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertNil(ShortsPlanImportService.reviewFileURL(in: folder))
        XCTAssertNil(ShortsPlanImportService.loadReviewText(in: folder))

        let review = "# Review\n\n- keep 100% of the wording\n"
        try write(review, to: "review-folder/plan_review.md")
        XCTAssertEqual(ShortsPlanImportService.reviewFileURL(in: folder)?.lastPathComponent, "plan_review.md")
        XCTAssertEqual(ShortsPlanImportService.loadReviewText(in: folder), review)

        try write("check body", to: "review-folder/plan_check.md")
        XCTAssertEqual(ShortsPlanImportService.reviewFileURL(in: folder)?.lastPathComponent, "plan_check.md")
        XCTAssertEqual(ShortsPlanImportService.loadReviewText(in: folder), "check body")
    }

    func testDetectPlanRequiresExactlyOnePlanSchemaJSON() throws {
        let folder = tempDir.appendingPathComponent("detect-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        try write(#"{"v":2,"title":"Pick"}"#, to: "detect-folder/pick.json")
        XCTAssertNil(ShortsPlanImportService.detectPlan(in: folder))

        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","scenes":[{"text":"One"}]}"#,
            to: "detect-folder/plan.json"
        )
        XCTAssertEqual(ShortsPlanImportService.detectPlan(in: folder)?.standardizedFileURL, planURL.standardizedFileURL)

        try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","scenes":[{"text":"Two"}]}"#,
            to: "detect-folder/second.json"
        )
        XCTAssertNil(ShortsPlanImportService.detectPlan(in: folder))
    }

    // MARK: - Project mapping without Pick + later linking

    func testPlanWithoutPickImportsThenApplyPickRemapsMediaOnly() throws {
        let plan = cleanPlan(
            title: "Desk gadget",
            product: ShortsPlanProduct(pickRef: nil, name: "Desk gadget"),
            scenes: [
                makeScene(id: 1, kind: "hook", role: "hook", text: "First line.", subtitle: "Sub one", mediaHint: "pick.images[0]", durationHint: 2),
                makeScene(id: 2, kind: "feature", role: "proof", text: "Second line.", mediaHint: "pick.videos[0]", durationHint: 4),
                makeScene(id: 3, kind: "price", role: "price", text: "Third line.", mediaHint: "pick.images[9]", durationHint: 3)
            ],
            hooks: ["Hook A"],
            ctas: ["CTA A"],
            thumbnailCopy: ["Thumb A"],
            descriptionPoints: ["Point A"]
        )
        let pick = try makePick(
            title: "Desk gadget",
            images: ["https://example.com/a.jpg", "https://example.com/b.jpg"],
            videos: ["https://example.com/v.mp4"]
        )

        var project = ShortsPlanImportService.makeProject(from: plan)
        XCTAssertEqual(project.title, "Desk gadget")
        XCTAssertEqual(project.products.count, 1)
        XCTAssertEqual(project.products[0].media.count, 0)
        XCTAssertTrue(project.scenes.allSatisfy { $0.mediaID == nil })
        XCTAssertEqual(project.planHooks, ["Hook A"])
        XCTAssertEqual(project.planCTAs, ["CTA A"])
        XCTAssertEqual(project.thumbnailCopy, ["Thumb A"])
        XCTAssertEqual(project.descriptionPoints, ["Point A"])
        XCTAssertNil(project.descriptionDraftPoints)

        let texts = project.scenes.map(\.text)
        let durations = project.scenes.map(\.duration)
        let productID = project.products[0].id

        ShortsPlanImportService.applyPick(pick, to: &project)

        XCTAssertEqual(project.products[0].id, productID)
        XCTAssertEqual(project.products[0].media.filter { $0.kind == .image }.count, 2)
        XCTAssertEqual(project.products[0].media.filter { $0.kind == .video }.count, 1)
        XCTAssertNotNil(project.scenes[0].mediaID)
        XCTAssertNotNil(project.scenes[1].mediaID)
        XCTAssertNil(project.scenes[2].mediaID)
        XCTAssertEqual(project.scenes.map(\.text), texts)
        XCTAssertEqual(project.scenes.map(\.duration), durations)
    }

    func testDescriptionDraftPointsAreManualAndExportedOnlyWhenApplied() {
        let plan = cleanPlan(
            scenes: [makeScene(id: 1, kind: "price", role: "price", text: "Price line.")],
            descriptionPoints: ["Battery life", "Quiet fan"]
        )
        var project = ShortsPlanImportService.makeProject(from: plan)

        let before = ExportExtras.description(project: project, language: .en)
        XCTAssertFalse(before.contains("• Battery life"))
        XCTAssertFalse(before.contains("• Quiet fan"))

        project.descriptionDraftPoints = project.descriptionPoints
        let after = ExportExtras.description(project: project, language: .en)
        XCTAssertTrue(after.contains("• Battery life"))
        XCTAssertTrue(after.contains("• Quiet fan"))
    }

    // MARK: - AppModel bridge

    func testApplyingPlanHookAndCTAUpdatesSubtitleAndDuration() throws {
        let hookText = "This is a much longer opening hook that should take more time to read than the placeholder."
        let ctaText = "Tap the link below and grab yours today before the deal ends."
        let plan = cleanPlan(
            scenes: [
                makeScene(id: 1, kind: "hook", role: "hook", text: "Hi.", durationHint: 1),
                makeScene(id: 2, kind: "feature", role: "feature", text: "Feature.", durationHint: 2),
                makeScene(id: 3, kind: "cta", role: "cta", text: "Bye.", durationHint: 1)
            ],
            hooks: [hookText],
            ctas: [ctaText]
        )
        let model = makeModel()
        var project = ShortsPlanImportService.makeProject(from: plan)
        project.scenes[0].duration = 1
        project.scenes[2].duration = 1
        model.project = project

        model.applyGadgetcutHook(at: 0)

        let hookScene = try XCTUnwrap(model.project?.scenes.first { $0.effectiveRole == .hook })
        XCTAssertEqual(hookScene.text, hookText)
        XCTAssertEqual(hookScene.subtitle, NarrationText.caption(for: hookText))
        XCTAssertEqual(hookScene.duration, hookScene.estimatedDuration)
        XCTAssertEqual(model.project?.variants?.selectedHook, 0)

        model.applyGadgetcutCTA(at: 0)

        let ctaScene = try XCTUnwrap(model.project?.scenes.first { $0.effectiveRole == .cta })
        XCTAssertEqual(ctaScene.text, ctaText)
        XCTAssertEqual(ctaScene.subtitle, NarrationText.caption(for: ctaText))
        XCTAssertEqual(ctaScene.duration, ctaScene.estimatedDuration)
        XCTAssertEqual(model.project?.variants?.selectedCTA, 0)
    }

    func testImportShortsPlanFailureLeavesOpenProjectUntouched() {
        let model = makeModel()
        model.project = Project(
            title: "Existing",
            products: [],
            scenes: [Scene(kind: .hook, text: "Keep me", duration: 2)]
        )
        let badData = Data(#"{"schema":"other.v1","scenes":[{"text":"Nope"}]}"#.utf8)

        model.importShortsPlan(
            data: badData,
            sourceName: "bad-plan.json",
            sourceURL: tempDir.appendingPathComponent("bad-plan.json"),
            folder: tempDir
        )

        XCTAssertEqual(model.project?.title, "Existing")
        XCTAssertEqual(model.project?.scenes.first?.text, "Keep me")
        XCTAssertEqual(model.banner?.code, "E-IMP-PLAN-0001")
        XCTAssertNil(model.report)
        XCTAssertNil(model.sourceName)
    }

    func testImportShortsPlanWithoutPickBuildsProject() throws {
        let model = makeModel()
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"No pick","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Hello desk."}]}"#,
            to: "no-pick/plan.json"
        )

        model.importShortsPlan(from: planURL)

        XCTAssertNotNil(model.project)
        XCTAssertEqual(model.project?.planSchema, ShortsPlanImportService.schemaValue)
        XCTAssertEqual(model.project?.scenes.count, 1)
        XCTAssertNil(model.project?.scenes.first?.mediaID)
        XCTAssertEqual(model.project?.products.first?.media.count, 0)
        XCTAssertFalse(model.hasSourcePick)
        XCTAssertEqual(model.sourceName, "plan.json")
        XCTAssertEqual(model.sourceURL?.standardizedFileURL, planURL.standardizedFileURL)
        XCTAssertNil(model.banner)
    }

    func testImportShortsPlanAsyncBuildsProject() async throws {
        let model = makeModel()
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Async plan","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Hello async."}]}"#,
            to: "async-plan/plan.json"
        )

        await model.importShortsPlanAsync(from: planURL)

        XCTAssertNotNil(model.project)
        XCTAssertEqual(model.project?.planSchema, ShortsPlanImportService.schemaValue)
        XCTAssertEqual(model.project?.scenes.count, 1)
        XCTAssertFalse(model.hasSourcePick)
        XCTAssertEqual(model.sourceName, "plan.json")
        XCTAssertEqual(model.sourceURL?.standardizedFileURL, planURL.standardizedFileURL)
        XCTAssertNil(model.banner)
    }

    func testImportShortsPlanAutoLinksReadableRelativePickRef() throws {
        let pickData = try makePickData(
            title: "Auto linked",
            images: ["https://example.com/a.jpg"],
            features: ["Feature"]
        )
        let pickURL = try write(pickData, to: "auto/pick.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: pickURL.path))
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Auto linked","product":{"pickRef":"pick.json","name":"Auto linked"},"scenes":[{"id":1,"kind":"hook","role":"hook","text":"Hello.","mediaHint":"pick.images[0]"}]}"#,
            to: "auto/plan.json"
        )
        let model = makeModel()

        model.importShortsPlan(from: planURL)

        XCTAssertTrue(model.hasSourcePick)
        XCTAssertEqual(model.project?.scenes.first?.mediaID, model.project?.products.first?.media.first?.id)
        XCTAssertEqual(model.project?.products.first?.media.filter { $0.kind == .image }.count, 1)
        XCTAssertEqual(model.sourceName, "plan.json")
        XCTAssertNil(model.banner)
    }

    func testOpenJSONDetectsSinglePlanButNeverAutoApplies() throws {
        let pickData = try makePickData(
            title: "Detected",
            images: ["https://example.com/detected.jpg"],
            features: ["Feature"]
        )
        let pickURL = try write(pickData, to: "detect-open/pick.json")
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Detected plan","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Plan line."}]}"#,
            to: "detect-open/plan.json"
        )
        let model = makeModel()

        model.openJSON(pickURL)

        XCTAssertEqual(model.pendingGadgetcutPlanURL?.standardizedFileURL, planURL.standardizedFileURL)
        XCTAssertTrue(model.attachGadgetcutReview)
        XCTAssertEqual(model.project?.title, "Detected")
        XCTAssertEqual(model.project?.scenes.count, 0)
    }

    func testOpenJSONDoesNotDetectWhenMultiplePlansExist() throws {
        let pickData = try makePickData(
            title: "Multiple",
            images: ["https://example.com/multiple.jpg"],
            features: ["Feature"]
        )
        let pickURL = try write(pickData, to: "detect-many/pick.json")
        try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","scenes":[{"text":"One"}]}"#,
            to: "detect-many/one.json"
        )
        try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","scenes":[{"text":"Two"}]}"#,
            to: "detect-many/two.json"
        )
        let model = makeModel()

        model.openJSON(pickURL)

        XCTAssertNil(model.pendingGadgetcutPlanURL)
        XCTAssertNotNil(model.project)
    }

    func testQueueGadgetcutPlanResetsReviewAttachmentAndReportsReviewName() throws {
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","scenes":[{"text":"One"}]}"#,
            to: "queue/plan.json"
        )
        try write("review body", to: "queue/plan_check.md")
        let model = makeModel()
        model.attachGadgetcutReview = false

        model.queueGadgetcutPlan(planURL)

        XCTAssertEqual(model.pendingGadgetcutPlanURL?.standardizedFileURL, planURL.standardizedFileURL)
        XCTAssertTrue(model.attachGadgetcutReview)
        XCTAssertTrue(model.pendingGadgetcutReviewAvailable)
        XCTAssertEqual(model.pendingGadgetcutReviewName, "plan_check.md")
    }

    func testImportShortsPlanHonorsReviewCheckbox() throws {
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Reviewed","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Hello."}]}"#,
            to: "review-toggle/plan.json"
        )
        let review = "# Review\nraw text stays\n"
        try write(review, to: "review-toggle/plan_check.md")

        let unchecked = makeModel()
        unchecked.attachGadgetcutReview = false
        unchecked.importShortsPlan(from: planURL)
        XCTAssertNil(unchecked.project?.planReviewText)

        let checked = makeModel()
        checked.attachGadgetcutReview = true
        checked.importShortsPlan(from: planURL)
        XCTAssertEqual(checked.project?.planReviewText, review)
    }

    func testLinkPickJSONRemapsMediaAndKeepsSceneTextAndTiming() throws {
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Link later","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Keep this text.","mediaHint":"pick.images[0]","durationHint":5},{"id":2,"kind":"price","role":"price","text":"And this.","mediaHint":"pick.videos[0]"}]}"#,
            to: "link/plan.json"
        )
        let model = makeModel()
        model.importShortsPlan(from: planURL)
        let texts = model.project?.scenes.map(\.text)
        let durations = model.project?.scenes.map(\.duration)
        XCTAssertNil(model.project?.scenes.first?.mediaID)
        XCTAssertFalse(model.hasSourcePick)

        let pickData = try makePickData(
            title: "Linked",
            images: ["https://example.com/a.jpg"],
            videos: ["https://example.com/v.mp4"],
            features: ["Feature"]
        )
        let pickURL = try write(pickData, to: "link/pick.json")
        model.linkPickJSON(data: pickData, sourceName: "pick.json", sourceURL: pickURL)

        XCTAssertTrue(model.hasSourcePick)
        XCTAssertEqual(model.project?.scenes.map(\.text), texts)
        XCTAssertEqual(model.project?.scenes.map(\.duration), durations)
        XCTAssertNotNil(model.project?.scenes[0].mediaID)
        XCTAssertNotNil(model.project?.scenes[1].mediaID)
        XCTAssertEqual(model.project?.products.first?.media.filter { $0.kind == .image }.count, 1)
        XCTAssertEqual(model.project?.products.first?.media.filter { $0.kind == .video }.count, 1)
        XCTAssertEqual(model.sourceName, "pick.json")
        XCTAssertNil(model.banner)
    }

    func testLinkPickJSONFailureLeavesPlanProjectUntouched() throws {
        let planURL = try write(
            #"{"schema":"gadgetcut.shorts_plan.v1","title":"Link failure","scenes":[{"id":1,"kind":"hook","role":"hook","text":"Stable."}]}"#,
            to: "link-fail/plan.json"
        )
        let model = makeModel()
        model.importShortsPlan(from: planURL)
        let sceneID = model.project?.scenes.first?.id
        let title = model.project?.title

        model.linkPickJSON(
            data: Data("{broken".utf8),
            sourceName: "broken.json",
            sourceURL: tempDir.appendingPathComponent("broken.json")
        )

        XCTAssertNotNil(model.banner)
        XCTAssertEqual(model.project?.title, title)
        XCTAssertEqual(model.project?.scenes.first?.id, sceneID)
        XCTAssertFalse(model.hasSourcePick)
    }

    func testLinkPickJSONIgnoresNonPlanProject() {
        let model = makeModel()
        model.project = Project(
            title: "Plain",
            products: [],
            scenes: [Scene(kind: .hook, text: "Plain scene", duration: 2)]
        )
        let data = (try? makePickData(title: "Other")) ?? Data()

        model.linkPickJSON(
            data: data,
            sourceName: "pick.json",
            sourceURL: tempDir.appendingPathComponent("pick.json")
        )

        XCTAssertEqual(model.project?.title, "Plain")
        XCTAssertNil(model.banner)
        XCTAssertFalse(model.hasSourcePick)
    }

    func testPickJSONV2RegressionAndFixtureDetection() throws {
        let pick = try loadPick()
        XCTAssertEqual(pick.v, 2)
        XCTAssertEqual(pick.title, "GMKtec K12 게이밍 미니 PC AMD Ryzen 7 H 255(업그레이드된 8745HS) 데스크탑 미니 컴퓨터 라데온 780M WiFi 6E/BT5.2, USB-C, 베어본")
        XCTAssertNil(PickImportService.validate(pick).blockingError)
        XCTAssertEqual(PickImportService.makeProduct(from: pick).media.count, 8)

        let detected = ShortsPlanImportService.detectPlan(in: Self.gadgetcutFolder)
        XCTAssertEqual(detected?.lastPathComponent, "shorts_plan.json")
    }
}
