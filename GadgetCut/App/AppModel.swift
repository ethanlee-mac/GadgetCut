import Foundation
import AppKit
import Combine
import UniformTypeIdentifiers

// MARK: - AppModel

@MainActor
final class AppModel: ObservableObject {
    enum Step: Int, CaseIterable, Identifiable {
        case importStep = 0
        case compose = 1
        case finish = 2

        var id: Int { rawValue }

        var titleKey: String {
            switch self {
            case .importStep: return "step.import"
            case .compose: return "step.compose"
            case .finish: return "step.finish"
            }
        }
    }

    enum ImportPhase: Equatable {
        case empty
        case loading(progress: Double, message: String)
        case ready
        case failed(AppError)
    }

    enum ScriptPhase: Equatable {
        case idle
        case generating
        case failed(AppError)
    }

    enum ScriptSource: String {
        case llm
        case local
    }

    // MARK: Published state

    @Published var step: Step = .importStep
    @Published var project: Project?
    @Published var report: ImportReport?
    @Published var sourceName: String?
    @Published var sourceURL: URL?
    @Published var importPhase: ImportPhase = .empty
    @Published var scriptPhase: ScriptPhase = .idle
    @Published var scriptSource: ScriptSource?
    @Published var selectedSceneID: UUID?
    @Published var selectedMediaID: UUID?
    /// Which product's media grid is shown on the import screen. Roundup
    /// projects contain several; single-product projects always point at the
    /// first one.
    @Published var selectedImportProductID: UUID?
    @Published var aspect: Aspect = .landscape
    @Published var playhead: Double = 0
    @Published var isPlaying = false
    /// Non-nil while playback is limited to one scene.
    @Published private(set) var scenePreviewID: UUID?
    @Published var exportPhase: ExportPhase = .idle
    @Published var exportAspectChoice: ExportAspectChoice = .current
    @Published private(set) var lastExportAspects: [Aspect] = []
    @Published private(set) var exportSidecarURLs: [URL] = []
    @Published var exportStartedAt: Date?
    @Published var exportRenderStartedAt: Date?
    @Published var showExportSheet = false
    /// URL import sheet (WKWebView based product page extraction).
    @Published var showURLImport = false
    @Published var exportUsedFallbackVoice = false
    @Published var banner: AppError?
    @Published var showDebugPanel = false
    /// Translation (dubbing) state for the compose screen.
    @Published var translationPhase: TranslationService.Phase = .idle
    @Published var lastTokenUsage: ScriptService.TokenUsage?
    @Published var isGeneratingPreview = false
    /// Non-nil while a single scene is being rewritten. The compose editor uses
    /// it to disable the button and show progress without blocking other edits.
    @Published var rewritingSceneID: UUID?
    /// User-saved subtitle styles, loaded from Application Support.
    @Published var subtitlePresets: [SubtitlePreset] = []

    // MARK: Dependencies

    let settingsStore: SettingsStore
    let mediaLibrary: MediaLibrary
    let scriptService: ScriptService
    let projectStore: ProjectStore
    let autosaveStore: AutosaveStore
    let subtitlePresetStore: SubtitlePresetStore
    let logger = DebugLogger.shared

    private var playbackTimer: Timer?
    private var playbackStartedAt = Date()
    private var playbackBase: Double = 0
    private var playbackLimit: Double?
    private var cancellables = Set<AnyCancellable>()
    private var exportTask: Task<Void, Never>?
    private let previewTTS = TTSService()
    private var voicePreviewSound: NSSound?
    /// The files used by the last Top N import, so a retry does not ask the
    /// user to pick them again.
    private var roundupURLs: [URL] = []

    convenience init() {
        self.init(
            settingsStore: SettingsStore(),
            mediaLibrary: MediaLibrary(),
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            autosaveStore: AutosaveStore()
        )
    }

    init(settingsStore: SettingsStore,
         mediaLibrary: MediaLibrary,
         scriptService: ScriptService,
         projectStore: ProjectStore,
         autosaveStore: AutosaveStore = AutosaveStore(),
         subtitlePresetStore: SubtitlePresetStore = SubtitlePresetStore()) {
        self.settingsStore = settingsStore
        self.mediaLibrary = mediaLibrary
        self.scriptService = scriptService
        self.projectStore = projectStore
        self.autosaveStore = autosaveStore
        self.subtitlePresetStore = subtitlePresetStore
        // Settings is a nested observable object. Forward its changes so screens
        // observing AppModel refresh when the language, paths, or toggles change.
        settingsStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        logger.info("App", "GadgetCut \(Bundle.main.shortVersion) launched · lang=\(settingsStore.language.resolvedCode)")
        subtitlePresets = subtitlePresetStore.load()
        logger.info("Preset", "subtitle presets loaded · \(subtitlePresets.count)")

        // Restore the last in-progress project after a crash or relaunch.
        if let restored = autosaveStore.load(), !restored.scenes.isEmpty {
            project = restored
            step = .compose
            selectedSceneID = restored.scenes.first?.id
            selectedImportProductID = restored.product?.id
            aspect = restored.aspect
            logger.info("Store", "autosave restored · \(restored.scenes.count) scenes · \(restored.products.count) products")
        }

        $project
            .dropFirst()
            .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
            .sink { [weak self] project in
                guard let self, let project, !project.scenes.isEmpty else { return }
                self.autosaveStore.save(project)
                self.logger.info("Store", "autosave saved · \(project.scenes.count) scenes")
            }
            .store(in: &cancellables)
    }

    // MARK: Localization

    func t(_ key: String) -> String {
        L10n.string(key, language: settingsStore.language)
    }

    func localizedError(_ error: AppError) -> String {
        t(error.messageKey)
    }

    // MARK: Voice

    /// The same configuration Export uses, so a successful preview really
    /// means the film will use this voice.
    var voiceConfiguration: TTSService.Configuration {
        TTSService.configuration(
            settings: settingsStore.settings,
            language: settingsStore.language,
            voiceLanguageOverride: project?.dubbingLanguage
        )
    }

    /// Reuses one service so the Qwen model stays warm between scene previews.
    /// Export still owns a separate service and shuts it down when it finishes.
    func synthesizeVoicePreview(text: String) async throws -> TTSService.Result {
        let result = try await previewTTS.synthesize(text: text, configuration: voiceConfiguration)
        voicePreviewSound?.stop()
        if let sound = NSSound(contentsOf: result.url, byReference: true) {
            voicePreviewSound = sound
            sound.play()
        }
        return result
    }

    // MARK: Derived

    var timeline: Timeline {
        guard let project else { return .empty }
        return TimelineBuilder.build(scenes: project.scenes)
    }

    var scenes: [Scene] { project?.scenes ?? [] }

    var selectedScene: Scene? {
        guard let project else { return nil }
        return project.scenes.first { $0.id == selectedSceneID }
    }

    var selectedSceneIndex: Int? {
        guard let project, let selectedSceneID else { return nil }
        return project.scenes.firstIndex { $0.id == selectedSceneID }
    }

    var product: Product? { project?.product }

    var importProducts: [Product] { project?.products ?? [] }

    var isRoundup: Bool { importProducts.count > 1 }

    /// Product whose media is currently shown on the import screen.
    var importProduct: Product? {
        guard let project else { return nil }
        if let id = selectedImportProductID,
           let match = project.products.first(where: { $0.id == id }) {
            return match
        }
        return project.product
    }

    /// 1-based rank of `importProduct` in a roundup, nil for single products.
    var importProductRank: Int? {
        guard isRoundup, let id = importProduct?.id,
              let index = importProducts.firstIndex(where: { $0.id == id }) else { return nil }
        return index + 1
    }

    func selectImportProduct(_ id: UUID) {
        guard importProducts.contains(where: { $0.id == id }) else { return }
        selectedImportProductID = id
        selectedMediaID = importProducts.first(where: { $0.id == id })?.primaryImage?.id
    }

    /// Resolves a scene's own product, falling back to the first product for
    /// older project files that do not carry `productID` on every scene.
    func product(for scene: Scene) -> Product? {
        guard let project else { return nil }
        if let id = scene.productID,
           let match = project.products.first(where: { $0.id == id }) {
            return match
        }
        return project.product
    }

    /// Media lookup used by the timeline and scene editor thumbnails. Without
    /// this a roundup would show the first product's images on every cut.
    func mediaAsset(for scene: Scene) -> MediaAsset? {
        guard let project else { return nil }
        switch scene.kind {
        case .intro:
            return project.intro
        case .outro:
            return project.outro
        default:
            guard let id = scene.mediaID else { return nil }
            return product(for: scene)?.media.first(where: { $0.id == id })
        }
    }

    var importProgress: Double {
        switch importPhase {
        case .loading(let progress, _): return progress
        default: return 0
        }
    }

    var importMessage: String {
        switch importPhase {
        case .loading(_, let message): return message
        case .failed(let error): return localizedError(error)
        default: return ""
        }
    }

    var canContinue: Bool {
        guard project != nil, report?.blockingError == nil else { return false }
        if case .loading = importPhase { return false }
        return true
    }

    var canExport: Bool {
        guard let project, !project.scenes.isEmpty, step == .finish else { return false }
        if case .rendering = exportPhase { return false }
        if case .preparing = exportPhase { return false }
        return true
    }

    var isExporting: Bool {
        switch exportPhase {
        case .preparing, .rendering: return true
        default: return false
        }
    }

    var exportProgress: Double {
        switch exportPhase {
        case .preparing: return 0
        case .rendering(let progress, _): return progress
        default: return 0
        }
    }

    var exportMessageKey: String {
        switch exportPhase {
        case .preparing: return "export.preparing"
        case .rendering(_, let message): return message
        case .finished: return "export.stage.done"
        case .failed: return "error.render.export"
        case .idle: return ""
        }
    }

    /// Aspects resolved from the picker. `.current` follows the preview so
    /// exporting what the user is looking at stays the default.
    var exportAspects: [Aspect] {
        exportAspectChoice.aspects(current: aspect)
    }

    /// The aspects actually rendered by the last export. Used by the HUD and
    /// completion sheet so a single-aspect run does not claim both files exist.
    var renderedAspects: [Aspect] {
        lastExportAspects.isEmpty ? exportAspects : lastExportAspects
    }

    var exportAspectSummary: String {
        renderedAspects.map(\.label).joined(separator: renderedAspects.count > 1 ? " → " : "")
    }

    var exportSheetMessage: String {
        guard renderedAspects.count == 1, let only = renderedAspects.first else {
            return t("export.sheet.message")
        }
        return t("export.sheet.message.single").replacingOccurrences(of: "{r}", with: only.label)
    }

    var exportURLs: [URL] {
        if case .finished(let urls) = exportPhase { return urls }
        return []
    }

    /// Video first, then SRT/TXT/PNG extras. The completion sheet and Reveal
    /// in Finder show the whole set.
    var exportFileURLs: [URL] {
        exportURLs + exportSidecarURLs
    }

    // MARK: Import

    func loadSample() {
        logger.info("Import", "[FEATURE] load sample")
        sourceName = SampleLibrary.fileName
        sourceURL = nil
        load(payload: SampleLibrary.payload, isSample: true)
    }

    func openJSONPanel() {
        let panel = NSOpenPanel()
        panel.title = t("import.openPanel.title")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            openJSON(url)
        }
    }

    /// Top N entry point: selecting two or more files builds one ranked
    /// roundup. A single file falls back to the normal import.
    func openRoundupPanel() {
        let panel = NSOpenPanel()
        panel.title = t("import.roundup.openTitle")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        if panel.urls.count < 2, let url = panel.urls.first {
            openJSON(url)
            return
        }
        openRoundup(urls: panel.urls)
    }

    /// File name order is the ranking. The local drafts are built immediately
    /// so the import screen can show a complete timeline; `대본 생성` can
    /// replace them with LLM drafts afterwards.
    func openRoundup(urls: [URL]) {
        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        logger.info("Import", "[FEATURE] open roundup · \(sorted.count) files")
        guard sorted.count >= 2 else {
            if let url = sorted.first { openJSON(url) }
            return
        }
        guard sorted.count <= RoundupBuilder.maxProducts else {
            let error = AppError(
                .input,
                3,
                messageKey: "error.input.roundupLimit",
                detail: "\(sorted.count) files > \(RoundupBuilder.maxProducts)"
            )
            banner = error
            logger.error("Import", "\(error.code) \(error.detail)")
            return
        }

        var payloads: [PickPayload] = []
        do {
            for url in sorted {
                payloads.append(try PickImportService.decode(Data(contentsOf: url)))
            }
        } catch let error as AppError {
            failImport(error)
            return
        } catch {
            failImport(AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription))
            return
        }

        let report = RoundupBuilder.report(payloads: payloads, language: settingsStore.language)
        self.report = report
        guard report.blockingError == nil else {
            importPhase = .failed(report.blockingError!)
            project = nil
            logger.error("Import", report.blockingError!.detail)
            return
        }

        let products = payloads.map { PickImportService.makeProduct(from: $0) }
        let drafts = products.map {
            scriptService.localDraft(product: $0, language: settingsStore.language)
        }
        let newProject = RoundupBuilder.project(
            products: products,
            drafts: drafts,
            language: settingsStore.language,
            stylePresetID: settingsStore.settings.stylePresetID,
            outputFolder: settingsStore.settings.outputFolder
        )
        project = newProject
        roundupURLs = sorted
        sourceName = RoundupBuilder.sourceName(productCount: products.count, language: settingsStore.language)
        sourceURL = nil
        selectedImportProductID = products.first?.id
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        scriptPhase = .idle
        scriptSource = nil
        step = .importStep
        logger.info("Import", "roundup assembled · \(products.count) products · \(newProject.scenes.count) scenes")
        Task { await resolveMedia(isSample: false) }
    }

    /// Retry button on the import error/check panel. Roundups remember their
    /// file list; single imports use the source file; samples reload themselves.
    func reloadSource() {
        if !roundupURLs.isEmpty {
            openRoundup(urls: roundupURLs)
        } else if let sourceURL {
            openJSON(sourceURL)
        } else {
            loadSample()
        }
    }

    func openJSON(_ url: URL) {
        logger.info("Import", "[FEATURE] open JSON · \(url.lastPathComponent)")
        sourceName = url.lastPathComponent
        sourceURL = url
        do {
            let data = try Data(contentsOf: url)
            let payload = try PickImportService.decode(data)
            let validation = PickImportService.validate(payload)
            guard validation.blockingError == nil else {
                report = validation
                importPhase = .failed(validation.blockingError!)
                project = nil
                return
            }
            load(payload: payload, isSample: false)
        } catch let error as AppError {
            failImport(error)
        } catch {
            failImport(AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription))
        }
    }

    func importClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            failImport(AppError(.input, 2, messageKey: "error.input.clipboard", detail: "Clipboard is empty"))
            return
        }
        do {
            let payload = try PickImportService.decode(text: text)
            let validation = PickImportService.validate(payload)
            guard validation.blockingError == nil else {
                report = validation
                importPhase = .failed(validation.blockingError!)
                project = nil
                return
            }
            sourceName = t("import.source.clipboard")
            sourceURL = nil
            load(payload: payload, isSample: false)
        } catch let error as AppError {
            failImport(error)
        } catch {
            failImport(AppError(.input, 2, messageKey: "error.input.clipboard", detail: error.localizedDescription))
        }
    }

    /// Entry point for payloads that did not come from a file (URL extraction).
    func importPayload(_ payload: PickPayload, name: String) {
        sourceName = name
        load(payload: payload, isSample: false)
    }

    private func load(payload: PickPayload, isSample: Bool) {
        let validation = PickImportService.validate(payload)
        report = validation
        guard validation.blockingError == nil else {
            importPhase = .failed(validation.blockingError!)
            project = nil
            return
        }
        var product = PickImportService.makeProduct(from: payload)
        if isSample {
            for index in product.media.indices where product.media[index].fileName.contains("ugreen") {
                product.media[index].suspectedWrongProduct = true
                product.media[index].isSelected = false
            }
        }
        var newProject = PickImportService.makeProject(from: product)
        newProject.stylePresetID = settingsStore.settings.stylePresetID
        newProject.subtitle.styles = [
            .landscape: .preset(settingsStore.settings.stylePresetID, aspect: .landscape),
            .portrait: .preset(settingsStore.settings.stylePresetID, aspect: .portrait)
        ]
        newProject.outputFolder = settingsStore.settings.outputFolder
        project = newProject
        roundupURLs = []
        selectedImportProductID = product.id
        sourceName = sourceName ?? payload.resolvedTitle
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        scriptPhase = .idle
        scriptSource = nil
        step = .importStep

        Task { await resolveMedia(isSample: isSample) }
    }

    private func resolveMedia(isSample: Bool) async {
        guard var working = project else { return }
        let total = max(working.products.count, 1)
        importPhase = .loading(progress: 0.15, message: t("import.loading.media"))
        let allowDownload = settingsStore.settings.autoDownloadMedia && !isSample
        for (offset, product) in working.products.enumerated() {
            if total > 1 {
                let message = t("import.loading.mediaItem")
                    .replacingOccurrences(of: "{i}", with: "\(offset + 1)")
                    .replacingOccurrences(of: "{n}", with: "\(total)")
                let progress = 0.15 + 0.70 * Double(offset) / Double(total)
                importPhase = .loading(progress: progress, message: message)
            }
            let resolved = await mediaLibrary.resolveAll(product, allowDownload: allowDownload)
            if let index = working.products.firstIndex(where: { $0.id == resolved.id }) {
                working.products[index] = resolved
            }
            project = working
        }
        importPhase = .loading(progress: 0.85, message: t("import.loading.checks"))
        refreshReportForMedia()
        importPhase = .ready
        selectedMediaID = importProduct?.primaryImage?.id
        let readyCount = working.products.flatMap(\.media).filter { $0.status == .ready }.count
        let mediaCount = working.products.flatMap(\.media).count
        logger.info("Import", "media ready · \(readyCount)/\(mediaCount) · lowRes \(working.products.map(\.lowResolutionCount).reduce(0, +))")
    }

    private func refreshReportForMedia() {
        guard var report, let project else { return }
        report.checks.removeAll { $0.titleKey == "import.check.resolution" || $0.titleKey == "import.check.wrongProduct" }
        for (index, product) in project.products.enumerated() {
            let prefix = project.products.count > 1
                ? "\(index + 1). \(NarrationText.shortTitle(product.source.resolvedTitle)) · "
                : ""
            if product.lowResolutionCount > 0 {
                report.checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.resolution",
                    detail: prefix + t("import.check.resolution.detail")
                        .replacingOccurrences(of: "{n}", with: "\(product.lowResolutionCount)")
                ))
            }
            let wrong = product.media.filter(\.suspectedWrongProduct).count
            if wrong > 0 {
                report.checks.append(ImportCheck(
                    severity: .warning,
                    titleKey: "import.check.wrongProduct",
                    detail: prefix + t("import.check.wrongProduct.detail")
                        .replacingOccurrences(of: "{n}", with: "\(wrong)")
                ))
            }
        }
        self.report = report
    }

    private func failImport(_ error: AppError) {
        logger.error("Import", "\(error.code) \(error.detail)")
        importPhase = .failed(error)
        project = nil
        report = nil
        banner = error
    }

    private var importProductIndex: Int {
        guard let project else { return 0 }
        if let id = selectedImportProductID,
           let index = project.products.firstIndex(where: { $0.id == id }) {
            return index
        }
        return 0
    }

    func toggleMedia(_ id: UUID) {
        guard var project, project.products.indices.contains(importProductIndex),
              let index = project.products[importProductIndex].media.firstIndex(where: { $0.id == id }) else { return }
        project.products[importProductIndex].media[index].isSelected.toggle()
        project.touch()
        self.project = project
        selectedMediaID = id
    }

    func selectAllMedia() {
        guard var project, project.products.indices.contains(importProductIndex) else { return }
        for index in project.products[importProductIndex].media.indices {
            project.products[importProductIndex].media[index].isSelected = true
        }
        project.touch()
        self.project = project
    }

    // MARK: Navigation

    func goToCompose() {
        guard canContinue else { return }
        step = .compose
        if selectedSceneID == nil { selectedSceneID = project?.scenes.first?.id }
        logger.info("Navigation", "step=compose")
    }

    /// CTA on the import screen: move to compose and immediately build a script.
    /// Uses the configured LLM when a key exists, otherwise the deterministic local draft.
    func startFromImport() async {
        guard canContinue else { return }
        goToCompose()
        await generateScript(useAI: !settingsStore.apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    func goToFinish() {
        guard project != nil else { return }
        step = .finish
        logger.info("Navigation", "step=finish")
    }

    func goBack() {
        switch step {
        case .importStep: break
        case .compose: step = .importStep
        case .finish: step = .compose
        }
    }

    // MARK: Script

    func generateScript(useAI: Bool) async {
        guard let current = project else { return }
        scriptPhase = .generating
        logger.info("Script", "[FEATURE] generate · source=\(useAI ? "llm" : "local") · products=\(current.products.count)")
        if current.products.count > 1 {
            await generateRoundupScript(products: current.products, useAI: useAI)
            return
        }
        guard let product = current.product else { return }
        do {
            let result: ScriptService.Result
            if useAI {
                result = try await scriptService.generate(
                    product: product,
                    settings: settingsStore.settings,
                    apiKey: settingsStore.apiKey,
                    language: settingsStore.language
                )
            } else {
                result = ScriptService.Result(
                    draft: scriptService.localDraft(product: product, language: settingsStore.language),
                    source: .local,
                    usage: nil
                )
            }
            apply(draft: result.draft, source: result.source, usage: result.usage)
        } catch let error as AppError {
            scriptPhase = .failed(error)
            banner = error
            logger.error("Script", "\(error.code) \(error.detail)")
        } catch {
            let appError = AppError(.net, 1, messageKey: "error.net.llm", detail: error.localizedDescription)
            scriptPhase = .failed(appError)
            banner = appError
        }
    }

    func useLocalDraft() async {
        await generateScript(useAI: false)
    }

    /// One LLM request per product, sequentially so a roundup never fires a
    /// burst of parallel calls. A product whose request fails keeps its local
    /// draft instead of aborting the whole shoot.
    private func generateRoundupScript(products: [Product], useAI: Bool) async {
        var drafts: [ScriptDraft] = []
        var usedLLM = false
        var usage: ScriptService.TokenUsage?
        for (index, product) in products.enumerated() {
            if useAI {
                do {
                    let result = try await scriptService.generate(
                        product: product,
                        settings: settingsStore.settings,
                        apiKey: settingsStore.apiKey,
                        language: settingsStore.language
                    )
                    drafts.append(result.draft)
                    usedLLM = true
                    usage = Self.add(usage, result.usage)
                    logger.info("Script", "roundup \(index + 1)/\(products.count) · llm")
                } catch {
                    logger.warn("Script", "roundup \(index + 1)/\(products.count) LLM failed · local fallback: \(error.localizedDescription)")
                    drafts.append(scriptService.localDraft(product: product, language: settingsStore.language))
                }
            } else {
                drafts.append(scriptService.localDraft(product: product, language: settingsStore.language))
            }
        }

        guard var live = self.project, live.products.count == products.count else {
            scriptPhase = .idle
            return
        }
        let scenes = RoundupBuilder.scenes(products: live.products, drafts: drafts, language: settingsStore.language)
        live.scenes = scenes
        live.touch()
        self.project = live
        selectedSceneID = scenes.first?.id
        scriptPhase = .idle
        scriptSource = usedLLM ? .llm : .local
        lastTokenUsage = usage
        playhead = 0
        step = .compose
        logger.info("Script", "applied roundup \(scenes.count) scenes · products=\(products.count) · source=\(usedLLM ? "llm" : "local")")
    }

    private static func add(
        _ lhs: ScriptService.TokenUsage?,
        _ rhs: ScriptService.TokenUsage?
    ) -> ScriptService.TokenUsage? {
        guard let rhs else { return lhs }
        guard let lhs else { return rhs }
        return ScriptService.TokenUsage(
            prompt: lhs.prompt + rhs.prompt,
            completion: lhs.completion + rhs.completion,
            total: lhs.total + rhs.total
        )
    }

    private func apply(draft: ScriptDraft, source: ScriptService.Source, usage: ScriptService.TokenUsage?) {
        guard var project, let product = project.product else { return }
        let newScenes = SceneFactory.scenes(from: draft, product: product)
        project.scenes = newScenes
        if project.title.isEmpty || project.title == "Untitled product" {
            project.title = draft.title
        }
        project.touch()
        self.project = project
        selectedSceneID = newScenes.first?.id
        scriptPhase = .idle
        scriptSource = source == .llm ? .llm : .local
        lastTokenUsage = usage
        playhead = 0
        step = .compose
        logger.info("Script", "applied \(newScenes.count) scenes · source=\(source.rawValue)")
    }

    // MARK: Scene editing

    /// Rewrites a single scene without touching the rest of the timeline.
    /// The service falls back to a deterministic local alternative when no API
    /// key is configured or both LLM attempts fail, so this never dead-ends.
    func rewriteScene(_ id: UUID) async {
        guard rewritingSceneID == nil,
              let current = project,
              let index = current.scenes.firstIndex(where: { $0.id == id }) else { return }
        let scene = current.scenes[index]
        guard let sceneProduct = product(for: scene) else { return }
        rewritingSceneID = id
        defer { rewritingSceneID = nil }
        logger.info("Script", "[FEATURE] rewrite scene · \(scene.kind.rawValue) · product=\(sceneProduct.source.resolvedTitle)")

        // In a roundup the prompt should only see the same product's scenes so
        // the rewrite does not borrow a line from another product.
        let siblingScenes = current.products.count > 1
            ? current.scenes.filter { $0.productID == scene.productID }
            : current.scenes
        let result = await scriptService.rewriteScene(
            product: sceneProduct,
            scene: scene,
            allScenes: siblingScenes,
            settings: settingsStore.settings,
            apiKey: settingsStore.apiKey,
            language: settingsStore.language
        )

        // Re-read the project after the await: the user may have edited another
        // scene while the request was in flight.
        guard var live = self.project,
              let liveIndex = live.scenes.firstIndex(where: { $0.id == id }) else { return }
        live.scenes[liveIndex].text = result.rewrite.text
        live.scenes[liveIndex].keyword = result.rewrite.keyword
        live.scenes[liveIndex].duration = live.scenes[liveIndex].estimatedDuration
        live.touch()
        self.project = live
        lastTokenUsage = result.usage ?? lastTokenUsage
        logger.info("Script", "rewrote scene \(id.uuidString.prefix(8)) · source=\(result.source.rawValue) · \(result.rewrite.text.count) chars")
    }

    func selectScene(_ id: UUID) {
        selectedSceneID = id
        if let timed = timeline.scenes.first(where: { $0.scene.id == id }) {
            playhead = timed.start + 0.01
        }
    }

    // MARK: Project title

    /// YouTube's title field is 100 characters. Keep the stored title inside
    /// that budget so the description and filename never need clipping.
    static let maxTitleLength = 100

    func updateProjectTitle(_ title: String) {
        guard var project else { return }
        let value = String(title.prefix(Self.maxTitleLength))
        guard project.title != value else { return }
        project.title = value
        project.touch()
        self.project = project
    }

    func updateSceneText(_ id: UUID, text: String) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].text = String(text.prefix(80))
        if project.scenes[index].duration <= 0 {
            project.scenes[index].duration = project.scenes[index].estimatedDuration
        }
        project.touch()
        self.project = project
    }

    // MARK: Translation

    /// Translates every spoken scene and swaps the narration for the
    /// translation. The previous wording stays in `originalText`.
    func translateScenes(to target: TranslationService.Target) async {
        guard var project else { return }
        let scenes = project.scenes
        guard !scenes.isEmpty else { return }
        translationPhase = .translating
        do {
            let translations = try await TranslationService().translate(
                scenes: scenes,
                target: target,
                settings: settingsStore.settings,
                apiKey: settingsStore.apiKey
            )
            guard !translations.isEmpty else {
                translationPhase = .idle
                return
            }
            for (id, text) in translations {
                guard let index = project.scenes.firstIndex(where: { $0.id == id }) else { continue }
                if project.scenes[index].originalText == nil {
                    project.scenes[index].originalText = project.scenes[index].text
                }
                project.scenes[index].text = String(text.prefix(80))
                project.scenes[index].duration = project.scenes[index].estimatedDuration
            }
            project.translationTarget = target.rawValue
            project.touch()
            self.project = project
            translationPhase = .idle
            logger.info("Translate", "\(translations.count) scenes → \(target.rawValue)")
        } catch {
            translationPhase = .failed((error as? AppError)?.detail ?? error.localizedDescription)
            logger.warn("Translate", "failed: \(error.localizedDescription)")
        }
    }

    /// Puts one scene back to the wording it had before the translation.
    func revertSceneTranslation(_ id: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        guard let original = project.scenes[index].originalText else { return }
        project.scenes[index].text = original
        project.scenes[index].originalText = nil
        project.scenes[index].duration = project.scenes[index].estimatedDuration
        if !project.scenes.contains(where: { $0.originalText != nil }) {
            project.translationTarget = nil
        }
        project.touch()
        self.project = project
    }

    /// Puts every scene back to the wording it had before the translation.
    func revertAllTranslations() {
        guard var project else { return }
        for index in project.scenes.indices {
            guard let original = project.scenes[index].originalText else { continue }
            project.scenes[index].text = original
            project.scenes[index].originalText = nil
            project.scenes[index].duration = project.scenes[index].estimatedDuration
        }
        project.translationTarget = nil
        project.touch()
        self.project = project
    }

    func updateSceneKind(_ id: UUID, kind: SceneKind) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].kind = kind
        project.touch()
        self.project = project
    }

    func updateSceneDuration(_ id: UUID, duration: Double) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].duration = min(max(duration, 1.0), 15.0).rounded(toPlaces: 2)
        project.touch()
        self.project = project
    }

    func updateSceneMedia(_ id: UUID, mediaID: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].mediaID = mediaID
        project.scenes[index].mediaStart = nil
        project.touch()
        self.project = project
    }

    /// Fills up to three feature scenes with the product's own video and spreads
    /// each cut's start point across the clip. Returns the number of scenes
    /// whose media or offset changed so the UI can report a real result.
    @discardableResult
    func applyAutoBroll() -> Int {
        guard var project, !project.products.isEmpty else { return 0 }
        let changed = BrollPlanner.apply(to: &project.scenes, products: project.products)
        guard changed > 0 else {
            logger.info("Compose", "auto B-roll · no change")
            return 0
        }
        project.touch()
        self.project = project
        logger.info("Compose", "auto B-roll · \(changed) scene(s)")
        return changed
    }

    func updateSceneMediaStart(_ id: UUID, start: Double) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        let scene = project.scenes[index]
        let product = scene.productID.flatMap { id in
            project.products.first(where: { $0.id == id })
        } ?? project.product
        let asset = product?.media.first(where: { $0.id == scene.mediaID })
        project.scenes[index].mediaStart = min(max(start, 0), scene.maxMediaStart(for: asset))
        project.touch()
        self.project = project
    }

    func updateSceneImageScale(_ id: UUID, scale: Double) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].imageScale = min(max(scale, 0.60), 1.25).rounded(toPlaces: 2)
        project.touch()
        self.project = project
    }

    func updateSceneMotion(_ id: UUID, motion: MotionKind) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].motion = motion
        project.touch()
        self.project = project
    }

    func updateSceneTransition(_ id: UUID, transition: TransitionKind) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].transition = transition
        project.touch()
        self.project = project
    }

    func addScene() {
        guard var project, let product = project.product else { return }
        var scene = SceneFactory.emptyScene(product: product)
        scene.text = t("scene.new.defaultText")
        scene.duration = scene.estimatedDuration
        project.scenes.append(scene)
        project.touch()
        self.project = project
        selectedSceneID = scene.id
    }

    func deleteScene(_ id: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes.remove(at: index)
        project.touch()
        self.project = project
        if selectedSceneID == id {
            selectedSceneID = project.scenes.isEmpty ? nil : project.scenes[min(index, project.scenes.count - 1)].id
        }
    }

    func moveScene(_ id: UUID, offset: Int) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard project.scenes.indices.contains(target) else { return }
        project.scenes.swapAt(index, target)
        project.touch()
        self.project = project
    }

    func duplicateScene(_ id: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        var copy = project.scenes[index]
        copy.id = UUID()
        project.scenes.insert(copy, at: index + 1)
        project.touch()
        self.project = project
        selectedSceneID = copy.id
    }

    // MARK: Subtitle

    func updateSubtitleStyle(_ mutate: (inout SubtitleStyle) -> Void) {
        guard var project else { return }
        var style = project.subtitle.style(for: aspect)
        mutate(&style)
        project.subtitle.setStyle(style, for: aspect)
        project.touch()
        self.project = project
    }

    func setSubtitlePosition(_ position: SubtitlePosition) {
        guard var project else { return }
        project.subtitle.setPosition(position, for: aspect)
        project.touch()
        self.project = project
    }

    func setWordByWord(_ enabled: Bool) {
        guard var project else { return }
        project.subtitle.wordByWord = enabled
        project.touch()
        self.project = project
    }

    func setWordsPerCaption(_ count: Int) {
        guard var project else { return }
        project.subtitle.wordsPerCaption = min(max(count, 1), 3)
        project.touch()
        self.project = project
    }

    func resetSubtitlePosition() {
        setSubtitlePosition(aspect.defaultSubtitlePosition)
    }

    func copyPositionToOtherAspect() {
        guard var project else { return }
        let other: Aspect = aspect == .landscape ? .portrait : .landscape
        project.subtitle.setPosition(project.subtitle.position(for: aspect), for: other)
        project.touch()
        self.project = project
    }

    func setStylePreset(_ id: String) {
        guard var project else { return }
        project.stylePresetID = id
        for ratio in Aspect.allCases {
            project.subtitle.setStyle(.preset(id, aspect: ratio), for: ratio)
        }
        project.touch()
        self.project = project
        settingsStore.settings.stylePresetID = id
    }

    // MARK: Subtitle style presets

    /// Saves the current look for both ratios. Re-saving with the same name
    /// updates that style instead of creating a duplicate.
    @discardableResult
    func saveCurrentSubtitlePreset(named name: String) -> SubtitlePreset? {
        guard let project else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var preset = SubtitlePreset(name: trimmed, subtitle: project.subtitle)
        if let index = subtitlePresets.firstIndex(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            preset.id = subtitlePresets[index].id
            preset.createdAt = subtitlePresets[index].createdAt
            subtitlePresets[index] = preset
        } else {
            subtitlePresets.append(preset)
        }
        guard persistSubtitlePresets() else { return nil }
        logger.info("Preset", "saved subtitle style · \(trimmed)")
        return preset
    }

    func applySubtitlePreset(_ id: String) {
        guard var project, let preset = subtitlePresets.first(where: { $0.id == id }) else { return }
        for aspect in Aspect.allCases {
            project.subtitle.setStyle(preset.style(for: aspect), for: aspect)
            project.subtitle.setPosition(preset.position(for: aspect), for: aspect)
        }
        project.touch()
        self.project = project
        logger.info("Preset", "applied subtitle style · \(preset.name)")
    }

    func deleteSubtitlePreset(_ id: String) {
        guard let index = subtitlePresets.firstIndex(where: { $0.id == id }) else { return }
        let removed = subtitlePresets.remove(at: index)
        guard persistSubtitlePresets() else {
            subtitlePresets.insert(removed, at: index)
            return
        }
        logger.info("Preset", "deleted subtitle style · \(removed.name)")
    }

    func exportSubtitlePreset(_ id: String) {
        guard let preset = subtitlePresets.first(where: { $0.id == id }) else { return }
        let panel = NSSavePanel()
        panel.title = t("finish.style.sharePresetTitle")
        let safeName = preset.name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(safeName).gadgetcut-preset.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SubtitlePresetStore.encodeShared(preset).write(to: url, options: .atomic)
            logger.info("Preset", "exported subtitle style · \(preset.name) → \(url.lastPathComponent)")
        } catch {
            let appError = AppError(.store, 2, messageKey: "error.store.preset", detail: error.localizedDescription)
            banner = appError
            logger.error("Preset", "\(appError.code) \(error.localizedDescription)")
        }
    }

    @discardableResult
    func importSubtitlePresetPanel() -> SubtitlePreset? {
        let panel = NSOpenPanel()
        panel.title = t("finish.style.importPresetTitle")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let imported = try SubtitlePresetStore.decodeShared(Data(contentsOf: url))
            var preset = imported
            if let index = subtitlePresets.firstIndex(where: {
                $0.name.caseInsensitiveCompare(imported.name) == .orderedSame
            }) {
                preset.id = subtitlePresets[index].id
                preset.createdAt = subtitlePresets[index].createdAt
                subtitlePresets[index] = preset
            } else {
                subtitlePresets.append(preset)
            }
            guard persistSubtitlePresets() else { return nil }
            logger.info("Preset", "imported subtitle style · \(imported.name) ← \(url.lastPathComponent)")
            return preset
        } catch {
            let appError = AppError(.store, 2, messageKey: "error.store.preset", detail: error.localizedDescription)
            banner = appError
            logger.error("Preset", "\(appError.code) \(error.localizedDescription)")
            return nil
        }
    }

    private func persistSubtitlePresets() -> Bool {
        do {
            try subtitlePresetStore.save(subtitlePresets)
            return true
        } catch {
            let appError = AppError(.store, 2, messageKey: "error.store.preset", detail: error.localizedDescription)
            banner = appError
            logger.error("Preset", "\(appError.code) \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Audio / intro / outro

    func setBGM(_ ref: BGMRef?) {
        guard var project else { return }
        var updated = ref
        updated?.volumeDB = settingsStore.settings.bgmVolumeDB
        project.bgm = updated
        project.touch()
        self.project = project
        settingsStore.settings.bgmPath = updated?.path ?? ""
        logger.info("Audio", updated == nil ? "BGM cleared" : "BGM set · \(URL(fileURLWithPath: updated!.path).lastPathComponent)")
    }

    func setIntroOutro(_ asset: MediaAsset?, isIntro: Bool) {
        guard var project else { return }
        if isIntro {
            project.intro = asset
        } else {
            project.outro = asset
        }
        project.touch()
        self.project = project
        logger.info("Media", "\(isIntro ? "intro" : "outro") \(asset == nil ? "cleared" : "set")")
    }

    // MARK: Playback

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard !isExporting, !scenes.isEmpty else { return }
        playbackLimit = nil
        scenePreviewID = nil
        if playhead >= timeline.totalDuration - 0.05 { playhead = 0 }
        playbackBase = playhead
        playbackStartedAt = Date()
        isPlaying = true
        startPlaybackTimer()
    }

    /// Plays only `sceneID`, from its start to its end, then pauses. This is
    /// the "preview this scene" transport; the project-level play button still
    /// starts from the current playhead and continues through every scene.
    func playScene(_ sceneID: UUID) {
        guard !isExporting,
              let timed = timeline.scenes.first(where: { $0.scene.id == sceneID }) else { return }
        pause()
        selectedSceneID = sceneID
        playhead = timed.start
        playbackBase = timed.start
        playbackStartedAt = Date()
        playbackLimit = timed.end
        scenePreviewID = sceneID
        isPlaying = true
        startPlaybackTimer()
    }

    func pause() {
        isPlaying = false
        playbackTimer?.invalidate()
        playbackTimer = nil
        playbackLimit = nil
        scenePreviewID = nil
    }

    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickPlayback() }
        }
    }

    private func tickPlayback() {
        guard isPlaying else { return }
        let elapsed = Date().timeIntervalSince(playbackStartedAt)
        playhead = playbackBase + elapsed
        let stopAt = playbackLimit ?? timeline.totalDuration
        if playhead >= stopAt {
            playhead = stopAt
            pause()
            return
        }
        // Keep the selected scene in sync while playing.
        if let current = timeline.scene(at: playhead), current.scene.id != selectedSceneID {
            selectedSceneID = current.scene.id
        }
    }

    func seek(to time: Double) {
        if scenePreviewID != nil {
            playbackLimit = nil
            scenePreviewID = nil
        }
        playhead = min(max(time, 0), timeline.totalDuration)
        if isPlaying {
            playbackBase = playhead
            playbackStartedAt = Date()
        }
        if let current = timeline.scene(at: playhead) {
            selectedSceneID = current.scene.id
        }
    }

    // MARK: Project store

    func saveProject() {
        guard let project else { return }
        let panel = NSSavePanel()
        panel.title = t("project.save.title")
        panel.nameFieldStringValue = "\(project.title).gadgetcut"
        panel.allowedContentTypes = [.gadgetCutProject]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try projectStore.save(project, to: url)
                logger.info("Store", "saved \(url.lastPathComponent)")
            } catch {
                let appError = AppError(.store, 1, messageKey: "error.store.project", detail: error.localizedDescription)
                banner = appError
                logger.error("Store", "\(appError.code) \(error.localizedDescription)")
            }
        }
    }

    func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.title = t("project.open.title")
        panel.allowedContentTypes = [.gadgetCutProject]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let loaded = try projectStore.load(from: url)
                project = loaded
                step = .compose
                selectedSceneID = loaded.scenes.first?.id
                selectedImportProductID = loaded.product?.id
                importPhase = .ready
                report = nil
                sourceName = url.lastPathComponent
                logger.info("Store", "opened \(url.lastPathComponent) · \(loaded.scenes.count) scenes · \(loaded.products.count) products")
            } catch {
                let appError = AppError(.store, 1, messageKey: "error.store.project", detail: error.localizedDescription)
                banner = appError
                logger.error("Store", "\(appError.code) \(error.localizedDescription)")
            }
        }
    }

    // MARK: Export

    func startExport() {
        guard canExport, let project else { return }
        let aspects = exportAspects
        guard !aspects.isEmpty else { return }
        // The preview and the exporter both draw with CoreText; letting the
        // preview timer run during export races the background renderer.
        pause()
        exportTask?.cancel()
        exportUsedFallbackVoice = false
        showExportSheet = false
        lastExportAspects = aspects
        exportSidecarURLs = []
        exportStartedAt = Date()
        exportRenderStartedAt = nil
        exportPhase = .preparing
        logger.info("Export", "[FEATURE] start · \(project.scenes.count) scenes · \(project.title) · \(aspects.map(\.label).joined(separator: "+"))")

        let settings = settingsStore.settings
        let language = settingsStore.language
        let exporter = ExportService()
        exportTask = Task { [weak self] in
            do {
                let result = try await exporter.export(
                    project: project,
                    settings: settings,
                    language: language,
                    aspects: aspects
                ) { fraction, message in
                    Task { @MainActor [weak self] in
                        guard let self, self.isExporting else { return }
                        if fraction >= 0.45, self.exportRenderStartedAt == nil {
                            self.exportRenderStartedAt = Date()
                        }
                        self.exportPhase = .rendering(progress: fraction, message: message)
                    }
                }
                guard !Task.isCancelled else { return }
                self?.finishExport(result)
            } catch is CancellationError {
                self?.logger.warn("Export", "cancelled")
                self?.exportPhase = .idle
                self?.exportStartedAt = nil
                self?.exportRenderStartedAt = nil
            } catch let error as AppError {
                self?.failExport(error)
            } catch {
                self?.failExport(AppError(.render, 1, messageKey: "error.render.export", detail: error.localizedDescription))
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        exportPhase = .idle
        exportStartedAt = nil
        exportRenderStartedAt = nil
        logger.warn("Export", "cancelled by user")
    }

    private func finishExport(_ result: ExportService.Result) {
        if var project {
            for index in project.scenes.indices {
                if let duration = result.sceneDurations[project.scenes[index].id] {
                    project.scenes[index].duration = duration
                }
            }
            project.touch()
            self.project = project
        }
        exportUsedFallbackVoice = result.usedFallbackVoice
        exportSidecarURLs = result.sidecars
        exportPhase = .finished(urls: result.urls)
        exportStartedAt = nil
        exportRenderStartedAt = nil
        showExportSheet = true
        if result.usedFallbackVoice {
            logger.warn("Export", "finished with macOS say fallback for at least one sentence")
        }
        logger.info("Export", "finished · \(result.urls.map(\.lastPathComponent).joined(separator: ", ")) · \(String(format: "%.1fs", result.totalDuration))")
    }

    private func failExport(_ error: AppError) {
        exportPhase = .failed(error)
        exportStartedAt = nil
        exportRenderStartedAt = nil
        banner = error
        logger.error("Export", "\(error.code) \(error.detail)")
    }

    func revealExport() {
        let urls = exportFileURLs
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func dismissExportSheet() {
        showExportSheet = false
        exportPhase = .idle
    }

    func dismissBanner() {
        banner = nil
    }

    func resetToEmpty() {
        pause()
        project = nil
        autosaveStore.clear()
        report = nil
        importPhase = .empty
        scriptPhase = .idle
        scriptSource = nil
        sourceName = nil
        sourceURL = nil
        step = .importStep
        selectedSceneID = nil
        selectedMediaID = nil
        playhead = 0
    }
}

// MARK: - Bundle helpers

extension Bundle {
    var shortVersion: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0"
    }
}

// MARK: - UTType

extension UTType {
    static var gadgetCutProject: UTType {
        UTType(exportedAs: "com.borasarang.GadgetCut.project", conformingTo: .package)
    }
}
