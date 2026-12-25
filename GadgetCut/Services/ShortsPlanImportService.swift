import Foundation

// MARK: - gadgetcut_plan shorts_plan.json v1 models

/// Minimal, forward-compatible view of a gadgetcut_plan `shorts_plan.json` (v1).
/// Unknown top-level / scene fields are ignored by Codable; fields the bridge
/// does not require are optional so valid plans with only `schema` + `scenes[]`
/// still import.
struct ShortsPlanPayload: Codable, Equatable {
    var schema: String?
    var mode: String?
    var promise: String?
    var title: String?
    var product: ShortsPlanProduct?
    var scenes: [ShortsPlanScene]
    var hooks: [String]?
    var ctas: [String]?
    var thumbnailCopy: [String]?
    var descriptionPoints: [String]?

    enum CodingKeys: String, CodingKey {
        case schema, mode, promise, title, product, scenes
        case hooks, ctas, thumbnailCopy, descriptionPoints
    }

    init(
        schema: String? = nil,
        mode: String? = nil,
        promise: String? = nil,
        title: String? = nil,
        product: ShortsPlanProduct? = nil,
        scenes: [ShortsPlanScene] = [],
        hooks: [String]? = nil,
        ctas: [String]? = nil,
        thumbnailCopy: [String]? = nil,
        descriptionPoints: [String]? = nil
    ) {
        self.schema = schema
        self.mode = mode
        self.promise = promise
        self.title = title
        self.product = product
        self.scenes = scenes
        self.hooks = hooks
        self.ctas = ctas
        self.thumbnailCopy = thumbnailCopy
        self.descriptionPoints = descriptionPoints
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try? container.decodeIfPresent(String.self, forKey: .schema)
        mode = try? container.decodeIfPresent(String.self, forKey: .mode)
        promise = try? container.decodeIfPresent(String.self, forKey: .promise)
        title = try? container.decodeIfPresent(String.self, forKey: .title)
        product = try? container.decodeIfPresent(ShortsPlanProduct.self, forKey: .product)
        scenes = (try? container.decodeIfPresent([ShortsPlanScene].self, forKey: .scenes)) ?? []
        hooks = try? container.decodeIfPresent([String].self, forKey: .hooks)
        ctas = try? container.decodeIfPresent([String].self, forKey: .ctas)
        thumbnailCopy = try? container.decodeIfPresent([String].self, forKey: .thumbnailCopy)
        descriptionPoints = try? container.decodeIfPresent([String].self, forKey: .descriptionPoints)
    }
}

struct ShortsPlanProduct: Codable, Equatable {
    var pickRef: String?
    var name: String?

    enum CodingKeys: String, CodingKey {
        case pickRef, name
    }

    init(pickRef: String? = nil, name: String? = nil) {
        self.pickRef = pickRef
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pickRef = try? container.decodeIfPresent(String.self, forKey: .pickRef)
        name = try? container.decodeIfPresent(String.self, forKey: .name)
    }
}

struct ShortsPlanScene: Codable, Equatable {
    var id: Int?
    var beat: String?
    var kind: String?
    var role: String?
    var layout: String?
    var text: String
    var subtitle: String?
    var keyword: String?
    var visual: String?
    var mediaHint: String?
    var sourceRef: String?
    var durationHint: Double?

    enum CodingKeys: String, CodingKey {
        case id, beat, kind, role, layout, text, subtitle, keyword
        case visual, mediaHint, sourceRef, durationHint
    }

    init(
        id: Int? = nil,
        beat: String? = nil,
        kind: String? = nil,
        role: String? = nil,
        layout: String? = nil,
        text: String = "",
        subtitle: String? = nil,
        keyword: String? = nil,
        visual: String? = nil,
        mediaHint: String? = nil,
        sourceRef: String? = nil,
        durationHint: Double? = nil
    ) {
        self.id = id
        self.beat = beat
        self.kind = kind
        self.role = role
        self.layout = layout
        self.text = text
        self.subtitle = subtitle
        self.keyword = keyword
        self.visual = visual
        self.mediaHint = mediaHint
        self.sourceRef = sourceRef
        self.durationHint = durationHint
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try? container.decodeIfPresent(Int.self, forKey: .id)
        beat = try? container.decodeIfPresent(String.self, forKey: .beat)
        kind = try? container.decodeIfPresent(String.self, forKey: .kind)
        role = try? container.decodeIfPresent(String.self, forKey: .role)
        layout = try? container.decodeIfPresent(String.self, forKey: .layout)
        text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? ""
        subtitle = try? container.decodeIfPresent(String.self, forKey: .subtitle)
        keyword = try? container.decodeIfPresent(String.self, forKey: .keyword)
        visual = try? container.decodeIfPresent(String.self, forKey: .visual)
        mediaHint = try? container.decodeIfPresent(String.self, forKey: .mediaHint)
        sourceRef = try? container.decodeIfPresent(String.self, forKey: .sourceRef)
        if let double = try? container.decodeIfPresent(Double.self, forKey: .durationHint) {
            durationHint = double
        } else if let int = try? container.decodeIfPresent(Int.self, forKey: .durationHint) {
            durationHint = Double(int)
        } else {
            durationHint = nil
        }
    }
}

// MARK: - ShortsPlanImportService

/// Bridge that imports a gadgetcut_plan `shorts_plan.json` (v1) into a GadgetCut project.
/// Kept next to `PickImportService` without changing it: Pick JSON v2 stays the
/// source of product media/metadata, while the plan supplies scenes, variants
/// and reference copy.
enum ShortsPlanImportService {
    static let schemaValue = "gadgetcut.shorts_plan.v1"
    static let supportedMode = "product"
    static let reviewFileNames = ["plan_check.md", "plan_review.md"]

    private static let allowedBeats = ["hook", "tension", "proof1", "proof2", "proof", "value", "loop"]
    private static let beatOrder: [String: Int] = [
        "hook": 0, "tension": 1, "proof1": 2, "proof2": 3,
        "proof": 4, "value": 5, "loop": 6
    ]
    private static let sourceRefPattern = #"^(pick\.[A-Za-z][A-Za-z0-9]*(\[[0-9]+\])?|scene\.[0-9]+|framing\.(pain|cta))$"#

    // MARK: Decode

    static func decode(_ data: Data) throws -> ShortsPlanPayload {
        do {
            let object = try JSONSerialization.jsonObject(with: data)
            guard object is [String: Any] else {
                throw AppError.shortsPlanInvalid(detail: "root: expected a JSON object")
            }
            return try JSONDecoder().decode(ShortsPlanPayload.self, from: data)
        } catch let error as AppError {
            DebugLogger.shared.error("Import", "shorts_plan decode failed: \(error.code)")
            throw error
        } catch {
            DebugLogger.shared.error("Import", "shorts_plan decode failed: \(error.localizedDescription)")
            throw AppError.shortsPlanInvalid(detail: error.localizedDescription)
        }
    }

    static func decode(text: String) throws -> ShortsPlanPayload {
        guard let data = text.data(using: .utf8) else {
            throw AppError.shortsPlanInvalid(detail: "Not valid UTF-8")
        }
        return try decode(data)
    }

    // MARK: Validate

    /// Schema + bridge gates. `.error` blocks the import; `.warning` is shown
    /// to the user and the import continues.
    static func validate(_ plan: ShortsPlanPayload, pick: PickPayload? = nil) -> ImportReport {
        var checks: [ImportCheck] = []

        // Schema version (hard).
        let schema = plan.schema?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if schema == schemaValue {
            checks.append(ImportCheck(severity: .ok, titleKey: "import.check.plan.schema", detail: schema))
        } else {
            let shown = schema.isEmpty ? "(missing)" : schema
            checks.append(ImportCheck(
                severity: .error,
                titleKey: "import.check.plan.schema",
                detail: "schema: expected \(schemaValue), got \(shown)"
            ))
        }

        // Mode: v1 only supports "product". Missing mode is tolerated for
        // minimal plans; any other value blocks.
        if let rawMode = plan.mode?.trimmingCharacters(in: .whitespacesAndNewlines), !rawMode.isEmpty {
            if rawMode == supportedMode {
                checks.append(ImportCheck(severity: .ok, titleKey: "import.check.plan.mode", detail: rawMode))
            } else {
                checks.append(ImportCheck(
                    severity: .error,
                    titleKey: "import.check.plan.mode",
                    detail: "mode: expected \(supportedMode), got \(rawMode)"
                ))
            }
        }

        // Scenes: at least one, each with non-empty text.
        guard !plan.scenes.isEmpty else {
            let detail = "scenes: empty — the plan has no scenes"
            checks.append(ImportCheck(severity: .error, titleKey: "import.check.plan.scenes", detail: detail))
            let error = AppError.shortsPlanEmpty(detail: detail)
            return ImportReport(checks: checks, blockingError: error)
        }

        for (index, scene) in plan.scenes.enumerated() {
            if scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                checks.append(ImportCheck(
                    severity: .error,
                    titleKey: "import.check.plan.sceneText",
                    detail: "scenes[\(index)].text: empty"
                ))
            }
        }

        // G1: ids must be 1...N, consecutive and unique.
        let ids = plan.scenes.enumerated().map { index, scene in scene.id ?? (index + 1) }
        var idErrors: [String] = []
        var seen: Set<Int> = []
        for (index, id) in ids.enumerated() {
            if !seen.insert(id).inserted {
                idErrors.append("scenes[\(index)].id: duplicate \(id)")
            }
        }
        let expectedIDs = Array(1...plan.scenes.count)
        if idErrors.isEmpty && ids.sorted() != expectedIDs {
            idErrors.append("scenes[].id: expected 1...\(plan.scenes.count), got \(ids)")
        }
        if idErrors.isEmpty {
            checks.append(ImportCheck(
                severity: .ok,
                titleKey: "import.check.plan.gate.ids",
                detail: "scenes 1...\(plan.scenes.count)"
            ))
        } else {
            for detail in idErrors {
                checks.append(ImportCheck(
                    severity: .error,
                    titleKey: "import.check.plan.gate.ids",
                    detail: "G1 \(detail)"
                ))
            }
        }

        // Unknown kind / role / layout -> warning + fallback (import continues).
        for (index, scene) in plan.scenes.enumerated() {
            if let rawKind = trimmed(scene.kind), !rawKind.isEmpty, SceneKind(rawValue: rawKind) == nil {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.kind",
                    detail: "scenes[\(index)].kind: unknown value \"\(rawKind)\" — using feature"
                ))
            }
            if let rawRole = trimmed(scene.role), !rawRole.isEmpty, SceneRole(rawValue: rawRole) == nil {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.role",
                    detail: "scenes[\(index)].role: unknown value \"\(rawRole)\" — using kind role"
                ))
            }
            if let rawLayout = trimmed(scene.layout), !rawLayout.isEmpty, SceneLayout(rawValue: rawLayout) == nil {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.layout",
                    detail: "scenes[\(index)].layout: unsupported value \"\(rawLayout)\" — using default layout"
                ))
            }
        }

        // G2: a price beat should exist.
        if plan.scenes.contains(where: { trimmed($0.kind) == SceneKind.price.rawValue }) {
            checks.append(ImportCheck(severity: .ok, titleKey: "import.check.plan.gate.price", detail: "kind=price present"))
        } else {
            checks.append(ImportCheck(
                severity: .warning,
                titleKey: "import.check.plan.gate.price",
                detail: "G2 no scene with kind=price"
            ))
        }

        // G3: beat order and aiSummary proof-bit match.
        let beats = plan.scenes.compactMap { trimmed($0.beat).flatMap { $0.isEmpty ? nil : $0 } }
        if !beats.isEmpty {
            var lastRank = -1
            var outOfOrder = false
            var unknown: [String] = []
            for beat in beats {
                guard let rank = beatOrder[beat] else {
                    unknown.append(beat)
                    continue
                }
                if rank < lastRank { outOfOrder = true }
                lastRank = max(lastRank, rank)
            }
            if outOfOrder {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.beat",
                    detail: "G3 beat order: \(beats.joined(separator: " → "))"
                ))
            }
            if !unknown.isEmpty {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.beat",
                    detail: "G3 unknown beat: \(unknown.joined(separator: ", "))"
                ))
            }
            if let pick, pick.aiSummary.count >= 3 {
                let proofBeats = beats.filter { ["proof1", "proof2", "proof"].contains($0) }.count
                if proofBeats != pick.aiSummary.count {
                    checks.append(ImportCheck(
                        severity: .warning,
                        titleKey: "import.check.plan.gate.beat",
                        detail: "G3 proof beats \(proofBeats) != aiSummary \(pick.aiSummary.count)"
                    ))
                }
            }
        }
        _ = allowedBeats // documented enum above

        // G4: sourceRef existence.
        let knownSceneIDs = Set(ids)
        var sourceErrors: [String] = []
        for (index, scene) in plan.scenes.enumerated() {
            guard let raw = trimmed(scene.sourceRef), !raw.isEmpty else { continue }
            if !matches(sourceRefPattern, raw) {
                sourceErrors.append("scenes[\(index)].sourceRef: \"\(raw)\" does not match sourceRef pattern")
                continue
            }
            if raw.hasPrefix("framing.") { continue }
            if raw.hasPrefix("scene.") {
                let rawID = String(raw.dropFirst("scene.".count))
                if let id = Int(rawID), knownSceneIDs.contains(id) { continue }
                sourceErrors.append("scenes[\(index)].sourceRef: scene.\(rawID) does not exist")
                continue
            }
            if let pick, !pickSourceExists(raw, pick: pick) {
                sourceErrors.append("scenes[\(index)].sourceRef: \(raw) not found in Pick JSON")
            }
        }
        if sourceErrors.isEmpty {
            let checked = plan.scenes.filter { trimmed($0.sourceRef)?.isEmpty == false }.count
            if checked > 0 {
                checks.append(ImportCheck(severity: .ok, titleKey: "import.check.plan.gate.sourceRef", detail: "\(checked) sourceRef checked"))
            }
        } else {
            for detail in sourceErrors {
                checks.append(ImportCheck(severity: .error, titleKey: "import.check.plan.gate.sourceRef", detail: "G4 \(detail)"))
            }
        }

        // G5: product.name vs Pick title.
        if let pick, let planName = trimmed(plan.product?.name), !planName.isEmpty {
            let pickTitle = pick.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if normalizedSpace(planName) != normalizedSpace(pickTitle) {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.name",
                    detail: "G5 product.name differs from Pick JSON title"
                ))
            }
        }

        // G6: beat=proof scenes are role=proof + kind=feature.
        for (index, scene) in plan.scenes.enumerated() {
            guard trimmed(scene.beat) == "proof" else { continue }
            if trimmed(scene.role) != SceneRole.proof.rawValue || trimmed(scene.kind) != SceneKind.feature.rawValue {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.proof",
                    detail: "G6 scenes[\(index)]: beat=proof expects role=proof and kind=feature"
                ))
            }
        }

        // G7: R6 numeric rule (2+ numeric tokens, model/spec-name digits excluded).
        for (index, scene) in plan.scenes.enumerated() {
            let count = numericTokenCount(in: scene.text)
            if count >= 2 {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.numeric",
                    detail: "G7 scenes[\(index)]: \(count) numeric tokens in narration"
                ))
            }
        }

        // G8: mediaHint range.
        if let pick {
            for (index, scene) in plan.scenes.enumerated() {
                guard let hint = trimmed(scene.mediaHint), !hint.isEmpty else { continue }
                if resolveMediaHint(hint, pick: pick) == nil {
                    checks.append(ImportCheck(
                        severity: .warning,
                        titleKey: "import.check.plan.gate.mediaHint",
                        detail: "G8 scenes[\(index)].mediaHint: \(hint) out of range — mediaID left empty"
                    ))
                }
            }
        }

        // G9: durationHint total.
        let hints = plan.scenes.compactMap { $0.durationHint }.filter { $0 > 0 }
        if !hints.isEmpty {
            let total = hints.reduce(0, +)
            if total < 3 || total > 120 {
                checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.plan.gate.duration",
                    detail: "G9 durationHint sum \(String(format: "%.1f", total))s outside 3...120s"
                ))
            }
        }

        let errorDetails = checks.filter { $0.severity == .error }.map(\.detail)
        let blocking: AppError? = errorDetails.isEmpty ? nil : AppError.shortsPlanInvalid(detail: errorDetails.joined(separator: "\n"))
        if blocking == nil {
            var mediaCount = 0
            if let pick {
                mediaCount = plan.scenes.filter { scene in
                    guard let hint = trimmed(scene.mediaHint), !hint.isEmpty else { return false }
                    return resolveMediaHint(hint, pick: pick) != nil
                }.count
                checks.append(ImportCheck(
                    severity: .ok,
                    titleKey: "import.check.plan.scenes",
                    detail: "\(plan.scenes.count) scenes · \(mediaCount) media hints matched"
                ))
            } else {
                checks.append(ImportCheck(
                    severity: .ok,
                    titleKey: "import.check.plan.scenes",
                    detail: "\(plan.scenes.count) scenes"
                ))
            }
        }
        return ImportReport(checks: checks, blockingError: blocking)
    }

    // MARK: Make project

    /// Maps a validated plan + optional Pick payload into a project. Without a
    /// Pick the product is synthesized from plan metadata, has no media and
    /// scenes keep `mediaID == nil` until "Pick JSON 연결" runs. Uses only the
    /// existing `Project`/`Scene` fields; user render/TTS/subtitle/BGM settings
    /// are applied by the caller, not here.
    static func makeProject(
        from plan: ShortsPlanPayload,
        pick: PickPayload? = nil,
        reviewText: String? = nil
    ) -> Project {
        let planTitle = trimmed(plan.title)?.nonEmpty
        let planProductName = trimmed(plan.product?.name)?.nonEmpty
        let product: Product
        if let pick {
            product = PickImportService.makeProduct(from: pick)
        } else {
            let synthetic = PickPayload(title: planTitle ?? planProductName ?? "Untitled product")
            product = Product(source: synthetic, media: [])
        }
        let title = planTitle ?? pick?.resolvedTitle ?? planProductName ?? product.source.resolvedTitle
        var project = Project(title: title, products: [product], scenes: [])

        project.planSchema = plan.schema
        project.planPickRef = trimmed(plan.product?.pickRef)?.nonEmpty
        project.planProductName = planProductName
        project.promise = plan.promise
        project.planHooks = plan.hooks
        project.planCTAs = plan.ctas
        project.thumbnailCopy = plan.thumbnailCopy
        project.descriptionPoints = plan.descriptionPoints
        project.planReviewText = reviewText

        let hooks = plan.hooks ?? []
        let ctas = plan.ctas ?? []
        if !hooks.isEmpty || !ctas.isEmpty {
            var variants = VariantSet()
            variants.hooks = hooks
            variants.ctas = ctas
            variants.selectedHook = 0
            variants.selectedCTA = 0
            variants.exportAllCombinations = false
            project.variants = variants
        }

        let imageAssets = product.media.filter { $0.kind == .image }
        let videoAssets = product.media.filter { $0.kind == .video }

        var scenes: [Scene] = []
        for scene in plan.scenes {
            let kind = trimmed(scene.kind).flatMap { SceneKind(rawValue: $0) } ?? .feature
            let role = trimmed(scene.role).flatMap { SceneRole(rawValue: $0) }
            let layout = trimmed(scene.layout).flatMap { SceneLayout(rawValue: $0) }
            let mediaID = resolveMediaHint(scene.mediaHint, images: imageAssets, videos: videoAssets)

            let hintDuration = scene.durationHint.flatMap { $0 > 0.5 && $0 <= 15 ? $0 : nil }
            var mapped = Scene(
                productID: product.id,
                kind: kind,
                text: scene.text,
                subtitle: scene.subtitle,
                keyword: scene.keyword,
                mediaID: mediaID?.id,
                role: role,
                layout: layout,
                duration: hintDuration ?? 0,
                beat: scene.beat,
                planKind: scene.kind,
                planRole: scene.role,
                planLayout: scene.layout,
                visual: scene.visual,
                sourceRef: scene.sourceRef,
                durationHint: scene.durationHint,
                planMediaHint: trimmed(scene.mediaHint)?.nonEmpty
            )
            if hintDuration == nil {
                mapped.duration = mapped.estimatedDuration
            }
            scenes.append(mapped)
        }
        project.scenes = scenes
        return project
    }

    /// Links a Pick JSON to a project built without one: replaces product
    /// metadata/media in place (keeping the product id scenes point at) and
    /// remaps `mediaID` from stored `planMediaHint`s. Scene text, timing and
    /// user settings are never touched.
    static func applyPick(_ pick: PickPayload, to project: inout Project) {
        let fresh = PickImportService.makeProduct(from: pick)
        guard let index = project.products.firstIndex(where: { $0.id == project.products.first?.id }) else {
            project.products = [fresh]
            return
        }
        var linked = fresh
        linked.id = project.products[index].id
        project.products[index] = linked
        let images = linked.media.filter { $0.kind == .image }
        let videos = linked.media.filter { $0.kind == .video }
        for sceneIndex in project.scenes.indices {
            if let hint = project.scenes[sceneIndex].planMediaHint {
                project.scenes[sceneIndex].mediaID = resolveMediaHint(hint, images: images, videos: videos)?.id
            }
        }
    }

    // MARK: Pick ref / review / auto detection

    /// Resolves `product.pickRef` relative to the plan's folder first, then as
    /// an absolute path. Only readable local files are accepted.
    static func resolvePickURL(_ pickRef: String, relativeTo folder: URL) -> URL? {
        let trimmed = pickRef.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default
        if trimmed.lowercased().hasPrefix("file://"), let url = URL(string: trimmed) {
            let path = url.path
            return fm.isReadableFile(atPath: path) ? url.standardizedFileURL : nil
        }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return nil
        }
        let relative = URL(fileURLWithPath: trimmed, relativeTo: folder).standardizedFileURL
        if fm.isReadableFile(atPath: relative.path) { return relative }
        let expanded = NSString(string: trimmed).expandingTildeInPath
        let absolute = URL(fileURLWithPath: expanded).standardizedFileURL
        if fm.isReadableFile(atPath: absolute.path) { return absolute }
        return nil
    }

    /// Finds a review record next to the plan: `plan_check.md` (pilot output)
    /// or `plan_review.md` (plan wording). Text is preserved raw.
    static func reviewFileURL(in folder: URL) -> URL? {
        for name in reviewFileNames {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.isReadableFile(atPath: url.path) { return url }
        }
        return nil
    }

    static func loadReviewText(in folder: URL) -> String? {
        guard let url = reviewFileURL(in: folder) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Detects a single gadgetcut_plan in the same folder (any `.json` whose
    /// top-level `schema` matches v1). Zero or multiple candidates -> nil so
    /// nothing is applied automatically.
    static func detectPlan(in folder: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var matches: [URL] = []
        for url in items where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (object["schema"] as? String) == schemaValue else { continue }
            matches.append(url)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    // MARK: Helpers

    static func resolveMediaHint(_ hint: String?, pick: PickPayload) -> MediaAsset? {
        guard let hint = trimmed(hint), !hint.isEmpty else { return nil }
        let product = PickImportService.makeProduct(from: pick)
        let images = product.media.filter { $0.kind == .image }
        let videos = product.media.filter { $0.kind == .video }
        return resolveMediaHint(hint, images: images, videos: videos)
    }

    static func resolveMediaHint(_ hint: String?, images: [MediaAsset], videos: [MediaAsset]) -> MediaAsset? {
        guard let hint = trimmed(hint), !hint.isEmpty else { return nil }
        guard let (list, index) = parseMediaHint(hint) else { return nil }
        let assets = list == "images" ? images : videos
        guard assets.indices.contains(index) else { return nil }
        return assets[index]
    }

    private static func parseMediaHint(_ hint: String) -> (list: String, index: Int)? {
        let pattern = #"^pick\.(images|videos)\[([0-9]+)\]$"#
        guard matches(pattern, hint) else { return nil }
        guard let open = hint.firstIndex(of: "["), let close = hint.firstIndex(of: "]") else { return nil }
        let listStart = hint.index(hint.startIndex, offsetBy: "pick.".count)
        let list = String(hint[listStart..<open])
        let rawIndex = String(hint[hint.index(after: open)..<close])
        guard let index = Int(rawIndex) else { return nil }
        return (list, index)
    }

    private static func pickSourceExists(_ sourceRef: String, pick: PickPayload) -> Bool {
        let body = String(sourceRef.dropFirst("pick.".count))
        var field = body
        var index: Int?
        if let open = body.firstIndex(of: "[") {
            field = String(body[..<open])
            let rawIndex = String(body[body.index(after: open)..<body.index(before: body.endIndex)])
            guard let parsed = Int(rawIndex) else { return false }
            index = parsed
        }

        let arrays: [String: [String]] = [
            "images": pick.images,
            "features": pick.features,
            "videos": pick.videos,
            "aiSummary": pick.aiSummary,
            "ai_summary": pick.aiSummary,
            "summary": pick.aiSummary
        ]
        let scalars: [String: String?] = [
            "title": pick.title,
            "brand": pick.brand,
            "priceText": pick.priceText,
            "price": pick.priceText,
            "currency": pick.currency,
            "description": pick.description,
            "rating": pick.rating,
            "url": pick.url,
            "originalUrl": pick.originalUrl,
            "affiliateUrl": pick.affiliateUrl,
            "marketplace": pick.marketplace,
            "error": pick.error
        ]

        if let index {
            guard let list = arrays[field] else { return false }
            return list.indices.contains(index)
        }
        if let list = arrays[field] { return !list.isEmpty }
        if let value = scalars[field] {
            return !(value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
        if field == "hasVideoTag" { return pick.hasVideoTag != nil }
        if field == "v" { return pick.v != nil }
        return false
    }

    private static func trimmed(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedSpace(_ value: String) -> String {
        value.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    /// G7 (R6): count numeric tokens that are not part of a model/spec name.
    static func numericTokenCount(in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:\.\d+)?"#) else { return 0 }
        let ns = text as NSString
        let found = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var count = 0

        let modelKeywords = [
            "ryzen", "intel", "core", "ultra", "snapdragon", "dimensity", "exynos",
            "radeon", "geforce", "rtx", "gtx", "wi-fi", "wifi", "bluetooth", "블루투스",
            "usb", "ddr", "lpddr", "pcie", "hdmi", "displayport", "thunderbolt",
            "windows", "macos", "android", "ios", "ryzen"
        ]
        let unitPattern = #"^(?:GHz|MHz|Hz|GB|TB|MB|KB|mAh|Wh|W|V|A|mm|cm|km|g|kg|fps|K|°|%|인치|와트|밀리)"#

        for match in found {
            let range = match.range
            let before = ns.substring(to: range.location)
            let after = ns.substring(from: range.location + range.length)

            // Attached to a Latin letter/spec suffix (4.9GHz, Wi-Fi 6E, USB3).
            if let first = before.last, first.isASCII, first.isLetter { continue }
            if let first = after.first, first.isASCII, first.isLetter { continue }

            // Followed by a unit/spec suffix (allow a single space).
            let afterTrimmed = after.hasPrefix(" ") ? String(after.dropFirst()) : after
            if matches(unitPattern, afterTrimmed) { continue }

            // Preceded nearby by a model/spec keyword (Ryzen 7 H 255, 블루투스 5.2).
            let context = String(before.suffix(24)).lowercased()
            if modelKeywords.contains(where: { context.contains($0) }) { continue }

            count += 1
        }
        return count
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
