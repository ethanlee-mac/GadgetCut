import Foundation

// MARK: - RoundupBuilder

/// Builds one ranked "Top N" timeline from several imported products.
///
/// File name order is the ranking: the first file becomes #1. Each product
/// gets a hook, a couple of features and its price; a single CTA closes the
/// video so the roundup does not ask for a click once per product.
enum RoundupBuilder {
    static let maxProducts = 10

    static func title(productCount: Int, language: AppLanguage) -> String {
        L10n.string("roundup.title", language: language)
            .replacingOccurrences(of: "{n}", with: "\(productCount)")
    }

    /// Preview shown before the project exists, e.g. while picking files.
    static func sourceName(productCount: Int, language: AppLanguage) -> String {
        L10n.string("roundup.source", language: language)
            .replacingOccurrences(of: "{n}", with: "\(productCount)")
    }

    static func featuresPerProduct(for productCount: Int) -> Int {
        productCount <= 2 ? 3 : 2
    }

    static func rankedHook(_ text: String, rank: Int, language: AppLanguage) -> String {
        let prefix = language.resolvedCode == "ko" ? "\(rank)위, " : "Number \(rank), "
        // Cap the body, not the assembled line: a body without spaces would
        // otherwise be trimmed back to the rank prefix alone.
        let body = NarrationText.cap(text, limit: max(8, 80 - prefix.count))
        return prefix + body
    }

    /// Converts aligned drafts into one timeline. `SceneFactory` is reused per
    /// product so image rotation, duration estimation and automatic B-roll stay
    /// identical to a single-product project.
    static func scenes(
        products: [Product],
        drafts: [ScriptDraft],
        language: AppLanguage
    ) -> [Scene] {
        let count = min(products.count, drafts.count)
        guard count > 0 else { return [] }
        let featureLimit = featuresPerProduct(for: count)
        var scenes: [Scene] = []

        for index in 0..<count {
            let product = products[index]
            let draft = drafts[index]
            var items: [ScriptSceneDraft] = []
            var featureCount = 0
            for item in draft.scenes {
                switch item.kind {
                case .hook:
                    guard !items.contains(where: { $0.kind == .hook }) else { continue }
                    var hook = item
                    hook.text = rankedHook(item.text, rank: index + 1, language: language)
                    items.append(hook)
                case .feature:
                    guard featureCount < featureLimit else { continue }
                    featureCount += 1
                    items.append(item)
                case .price:
                    guard !items.contains(where: { $0.kind == .price }) else { continue }
                    items.append(item)
                case .intro, .outro, .cta:
                    continue
                }
            }

            let productDraft = ScriptDraft(
                title: draft.title,
                hook: items.first?.text,
                scenes: items,
                description: draft.description,
                titleVariants: draft.titleVariants
            )
            scenes.append(contentsOf: SceneFactory.scenes(from: productDraft, product: product))
        }

        if let lastProduct = products.last, let lastDraft = drafts.last {
            let cta = lastDraft.scenes.first(where: { $0.kind == .cta })
                ?? ScriptSceneDraft(
                    kind: .cta,
                    text: L10n.string("roundup.cta", language: language),
                    visual: "cta",
                    keyword: language.resolvedCode == "ko" ? "설명란" : "description"
                )
            let ctaDraft = ScriptDraft(
                title: lastDraft.title,
                hook: cta.text,
                scenes: [cta],
                description: nil,
                titleVariants: nil
            )
            var ctaScenes = SceneFactory.scenes(from: ctaDraft, product: lastProduct)
            // The closing CTA belongs to the whole roundup: dropping productID
            // lets the renderer show the project title instead of the last item.
            for index in ctaScenes.indices {
                ctaScenes[index].productID = nil
            }
            scenes.append(contentsOf: ctaScenes)
        }

        return scenes
    }

    static func project(
        products: [Product],
        drafts: [ScriptDraft],
        language: AppLanguage,
        stylePresetID: String,
        outputFolder: String
    ) -> Project {
        var project = Project(
            title: title(productCount: products.count, language: language),
            products: products,
            scenes: scenes(products: products, drafts: drafts, language: language)
        )
        project.stylePresetID = stylePresetID
        project.subtitle.styles = [
            .landscape: .preset(stylePresetID, aspect: .landscape),
            .portrait: .preset(stylePresetID, aspect: .portrait)
        ]
        project.outputFolder = outputFolder
        return project
    }

    /// One report for the import check panel. Per-product warnings keep their
    /// rank prefix; blocking errors are joined so a single bad file names the
    /// concretely invalid field instead of failing silently.
    static func report(payloads: [PickPayload], language: AppLanguage = .system) -> ImportReport {
        var checks: [ImportCheck] = [
            ImportCheck(
                severity: .ok,
                titleKey: "import.roundup.check",
                detail: L10n.string("import.roundup.checkDetail", language: language)
                    .replacingOccurrences(of: "{n}", with: "\(payloads.count)")
            )
        ]
        var errors: [String] = []
        for (index, payload) in payloads.enumerated() {
            let report = PickImportService.validate(payload)
            for check in report.checks where check.severity != .ok {
                var prefixed = check
                prefixed.detail = "\(index + 1). \(check.detail)"
                checks.append(prefixed)
            }
            if let error = report.blockingError {
                errors.append("\(index + 1). \(error.detail)")
            }
        }
        let blocking: AppError? = errors.isEmpty ? nil : AppError(
            .input,
            1,
            messageKey: "error.input.pick",
            detail: errors.joined(separator: "\n")
        )
        return ImportReport(checks: checks, blockingError: blocking)
    }
}