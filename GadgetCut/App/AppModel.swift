import Foundation
import AppKit
import AVFoundation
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

    /// What the save hint shows. The old static "자동 저장됨" lied after a
    /// failed write or while edits were still waiting for the debounce.
    enum SaveState: Equatable {
        case idle
        case dirty
        case saving
        case saved(Date)
        case failed
    }

    // MARK: Published state

    @Published var step: Step = .importStep
    @Published var project: Project?
    @Published var report: ImportReport?
    @Published var sourceName: String?
    @Published var sourceURL: URL?
    /// A gadgetcut_plan `shorts_plan.json` waiting for the explicit "Import gadgetcut_plan"
    /// click. Auto-detection and file selection only queue it here.
    @Published var pendingGadgetcutPlanURL: URL?
    /// Review attachment checkbox for the queued plan. Defaults ON and is
    /// reset whenever a new plan is queued.
    @Published var attachGadgetcutReview = true
    @Published var importPhase: ImportPhase = .empty
    @Published var scriptPhase: ScriptPhase = .idle
    /// Live pipeline stage for the generating screen. Nil outside a run.
    @Published private(set) var scriptProgress: ScriptProgress?
    @Published var scriptSource: ScriptSource?
    @Published var selectedSceneID: UUID?
    @Published var selectedMediaID: UUID?
    /// Which product's media grid is shown on the import screen. Roundup
    /// projects contain several; single-product projects always point at the
    /// first one.
    @Published var selectedImportProductID: UUID?
    /// Preview ratio. It is part of the document, so opening a saved project
    /// restores the ratio the user exported it with.
    @Published var aspect: Aspect = .landscape {
        didSet {
            guard !isRestoringAspect else { return }
            switchAspect(from: oldValue)
        }
    }
    @Published var playhead: Double = 0
    @Published var isPlaying = false
    /// True while the narration track for the current timeline is being
    /// prepared (cache misses only). Playback runs silently until it joins.
    @Published private(set) var isPreparingVoicePreview = false
    /// Non-nil while playback is limited to one scene.
    @Published private(set) var scenePreviewID: UUID?
    @Published var exportAspectChoice: ExportAspectChoice = .current
    /// Where the project package lives, once it is saved.
    @Published private(set) var projectURL: URL?
    /// Monotonic token for background opens/imports; a stale result is dropped.
    private var openRequestGeneration = 0
    /// Test-only barrier for background JSON preloads. Production leaves this
    /// nil; tests use it to force an older read to finish after a newer one.
    var jsonPreloadBarrier: (@Sendable (URL) async -> Void)?
    /// Verbatim Pick JSON this document was imported from. Nil for roundups
    /// and for projects saved by builds that did not keep the source.
    private var sourcePickData: Data?
    /// Drives the "restart from source" action without exposing the payload.
    @Published private(set) var hasSourcePick = false
    /// Live save feedback for the compose/finish hints.
    @Published private(set) var saveState: SaveState = .idle
    /// Short confirmation after File > Save; cleared automatically.
    @Published private(set) var saveToast: String?
    /// URL import sheet (WKWebView based product page extraction).
    @Published var showURLImport = false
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
    /// Export queue shared by every window.
    let exportCoordinator: ExportCoordinator
    /// The managed folder that holds every project.
    let library: ProjectLibrary

    /// The window that hosts this document. `AppState` uses it to follow focus
    /// and to flush autosave on close.
    weak var window: NSWindow?

    private var playbackTimer: Timer?
    private var playbackStartedAt = Date()
    private var playbackBase: Double = 0
    private var playbackLimit: Double?
    private var cancellables = Set<AnyCancellable>()
    private let previewTTS: TTSService
    /// Test seams: production uses `TranslationService` and `previewTTS`.
    typealias TranslationHandler = @Sendable ([Scene], TranslationService.Target, AppSettings, String) async throws -> [UUID: String]
    typealias PreviewSynthesizer = @Sendable (String, TTSService.Configuration) async throws -> TTSService.Result
    private let translationHandler: TranslationHandler
    private let previewSynthesizer: PreviewSynthesizer
    private(set) var voicePreviewSound: NSSound?
    private var voicePreviewGeneration = 0
    private var voicePlayer: AVAudioPlayer?
    private var saveToastTask: Task<Void, Never>?
    /// Project whose package save is currently running off the main thread.
    private var savingProjectID: UUID?
    private var voiceTrack: VoicePreviewMixer.Track?
    /// Measured scene lengths the transport is currently using. Cleared by the
    /// signature check in `timeline` as soon as the words change.
    private var previewTimeline: Timeline?
    private var previewTimelineSignature: String?
    private var voicePrepareTask: Task<Void, Never>?
    /// Bumped on pause/seek so a track that finishes preparing late cannot
    /// start on top of a paused or retargeted timeline.
    private var voiceGeneration = 0
    /// The files used by the last Top N import, so a retry does not ask the
    /// user to pick them again.
    private var roundupURLs: [URL] = []
    /// The gadgetcut_plan file and decoded payload behind the current project, so
    /// retry re-imports the plan and later Pick linking can refresh checks.
    private(set) var sourcePlanURL: URL?
    private var sourcePlan: ShortsPlanPayload?
    /// Bumped whenever the window turns into a different document. A media
    /// download or LLM request that finishes afterwards must not write into
    /// the new project.
    private var importGeneration = 0
    private var scriptGeneration = 0
    private var translationGeneration = 0
    private var mediaTask: Task<Void, Never>?
    /// Autosave encoding and disk writes leave the main actor. Generation
    /// invalidates late results so an older snapshot cannot overwrite the
    /// newer save state or target.
    private let autosaveQueue = DispatchQueue(label: "com.borasarang.GadgetCut.autosave", qos: .utility)
    private var autosaveGeneration = 0
    /// Film content at the moment the current ratio was entered. A ratio is
    /// only snapshotted when the user actually changed something before
    /// switching away, so simply flipping ratios never creates two copies.
    private var aspectEntryContent: AspectContent?
    private var aspectEntryRatio: Aspect?
    /// Set while `openProject` restores the saved ratio: the loaded live fields
    /// already belong to that ratio and must not be treated as an edit.
    private var isRestoringAspect = false

    convenience init() {
        self.init(
            settingsStore: .shared,
            mediaLibrary: .shared,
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
         subtitlePresetStore: SubtitlePresetStore = SubtitlePresetStore(),
         exportCoordinator: ExportCoordinator? = nil,
         library: ProjectLibrary = ProjectLibrary(),
         tts: TTSService? = nil,
         translate: TranslationHandler? = nil,
         previewSynthesize: PreviewSynthesizer? = nil) {
        self.settingsStore = settingsStore
        self.mediaLibrary = mediaLibrary
        self.scriptService = scriptService
        self.projectStore = projectStore
        self.autosaveStore = autosaveStore
        self.subtitlePresetStore = subtitlePresetStore
        self.library = library
        let ttsService = tts ?? TTSService()
        self.previewTTS = ttsService
        self.translationHandler = translate ?? { scenes, target, settings, apiKey in
            try await TranslationService().translate(
                scenes: scenes,
                target: target,
                settings: settings,
                apiKey: apiKey
            )
        }
        self.previewSynthesizer = previewSynthesize ?? { text, configuration in
            try await ttsService.synthesize(text: text, configuration: configuration)
        }
        self.exportCoordinator = exportCoordinator ?? ExportCoordinator(tts: self.previewTTS)
        // Settings is a nested observable object. Forward its changes so screens
        // observing AppModel refresh when the language, paths, or toggles change.
        settingsStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        subtitlePresets = subtitlePresetStore.load()
        logger.info("Preset", "subtitle presets loaded · \(subtitlePresets.count)")

        // Report edits as soon as they land; the write waits for the debounce.
        $project
            .dropFirst()
            .sink { [weak self] project in
                guard let self else { return }
                self.autosaveGeneration += 1
                if let project, !project.scenes.isEmpty || self.projectURL != nil {
                    self.saveState = .dirty
                } else {
                    self.saveState = .idle
                }
            }
            .store(in: &cancellables)

        $project
            .dropFirst()
            .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
            .sink { [weak self] project in
                // An empty scene list is a valid state for a document that
                // already lives in a package: deleting every scene must be
                // written too, or the stale snapshot brings them back. A new,
                // unsaved project with no scenes stays out of the snapshot.
                guard let self, let project else { return }
                guard !project.scenes.isEmpty || self.projectURL != nil else { return }
                self.autosaveGeneration += 1
                let generation = self.autosaveGeneration
                let scenes = project.scenes.count
                let snapshot = project
                let store = self.autosaveStore
                self.saveState = .saving
                self.autosaveQueue.async { [weak self] in
                    let written = store.write(snapshot)
                    Task { @MainActor [weak self] in
                        guard let self, self.autosaveGeneration == generation else { return }
                        self.saveState = written ? .saved(Date()) : .failed
                        if written {
                            self.logger.info("Store", "autosave saved · \(scenes) scenes")
                        } else {
                            self.logger.warn("Store", "autosave failed · \(scenes) scenes")
                        }
                    }
                }
            }
            .store(in: &cancellables)
    }

    /// Waits for any queued autosave writes and invalidates late UI results.
    private func drainAutosaveWrites() {
        autosaveGeneration += 1
        autosaveQueue.sync {}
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
            voiceLanguageOverride: project?.dubbingLanguage,
            voiceProfileID: project?.voiceProfileID
        )
    }

    /// Reuses one service so the Qwen model stays warm between scene previews.
    /// Export still owns a separate service and shuts it down when it finishes.
    func synthesizeVoicePreview(text: String) async throws -> TTSService.Result {
        voicePreviewGeneration += 1
        let generation = voicePreviewGeneration
        let result = try await previewSynthesizer(text, voiceConfiguration)
        // A stop/dismiss or a newer audition while synthesis was in flight wins.
        guard generation == voicePreviewGeneration else { return result }
        voicePreviewSound?.stop()
        // A single-sentence audition takes over from the timeline track, which
        // would otherwise keep speaking underneath it.
        voicePlayer?.pause()
        voicePlayer = nil
        if let sound = NSSound(contentsOf: result.url, byReference: true) {
            voicePreviewSound = sound
            sound.play()
        }
        return result
    }

    /// Synthesizes a one-shot sample for an explicitly chosen voice profile and
    /// leaves playback to the caller, so the compose footer can offer a real
    /// play/stop toggle while comparing voices.
    func synthesizeVoiceSample(text: String, profileID: UUID?) async throws -> TTSService.Result {
        // Silence the shared audition player and the timeline so two voices
        // never speak on top of each other.
        voicePreviewGeneration += 1
        voicePreviewSound?.stop()
        voicePreviewSound = nil
        voicePlayer?.pause()
        voicePlayer = nil
        let configuration = TTSService.configuration(
            settings: settingsStore.settings,
            language: settingsStore.language,
            voiceLanguageOverride: project?.dubbingLanguage,
            voiceProfileID: profileID
        )
        return try await previewTTS.synthesize(text: text, configuration: configuration)
    }

    func stopVoicePreview() {
        voicePreviewGeneration += 1
        voicePreviewSound?.stop()
        voicePreviewSound = nil
    }

    // MARK: Derived

    var timeline: Timeline {
        guard let project else { return .empty }
        let signature = PreviewTimeline.signature(
            project: project,
            settings: settingsStore.settings,
            language: settingsStore.language
        )
        if let previewTimeline, previewTimelineSignature == signature {
            return previewTimeline
        }
        // Until the voice pass measures the sentences, the transport follows
        // the editor's estimate; `startPlayback` then swaps in the measured
        // lengths the narration track was actually mixed at.
        let estimate = PreviewTimeline.timeline(
            project: project,
            settings: settingsStore.settings,
            language: settingsStore.language,
            configuration: voiceConfiguration,
            tts: previewTTS,
            measured: false
        )
        previewTimeline = estimate
        previewTimelineSignature = signature
        return estimate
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

    /// Product the top bar's "View product" button follows: the selected
    /// product on the Import step, the selected scene's product on Compose,
    /// and the first product otherwise.
    var focusedProduct: Product? {
        guard let project else { return nil }
        if step == .importStep { return importProduct }
        if let scene = project.scenes.first(where: { $0.id == selectedSceneID }) {
            return product(for: scene)
        }
        return project.product
    }

    /// Canonical http(s) product page for `focusedProduct`. Payloads can omit
    /// the link or carry a non-web value; those show no open button.
    var focusedProductLinkURL: URL? {
        guard let raw = focusedProduct?.source.productLink,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false else { return nil }
        return url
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
        case .loading(let progress, _):
            // Media is the long part of an import. While a download batch is
            // running its measured counters replace the coarse placeholder
            // step, so the bar moves with real work instead of a timer.
            if let stats = mediaLibrary.downloadStats, stats.total > 0 {
                return 0.15 + 0.70 * stats.fraction
            }
            return progress
        default:
            return 0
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

    /// A script is on the timeline, so regenerating would discard compose
    /// edits. The import CTA asks before it goes ahead.
    var hasExistingScript: Bool {
        guard let project else { return false }
        return project.scenes.contains {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var canExport: Bool {
        guard let project, !project.scenes.isEmpty, step == .finish else { return false }
        return !isExporting
    }

    /// True while this project sits in the export queue or is rendering.
    var isExporting: Bool {
        guard let project else { return false }
        return exportCoordinator.isExporting(projectID: project.id)
    }

    /// Progress of this project's export, 0...1.
    var exportProgress: Double {
        guard let project, let job = exportCoordinator.job(forProject: project.id) else { return 0 }
        return job.progress
    }

    /// The export job of this project, if there is one.
    var exportJob: ExportCoordinator.Job? {
        guard let project else { return nil }
        return exportCoordinator.job(forProject: project.id)
    }

    /// Aspects resolved from the picker. `.current` follows the preview so
    /// exporting what the user is looking at stays the default.
    var exportAspects: [Aspect] {
        exportAspectChoice.aspects(current: aspect)
    }

    /// The ratios this window will render. The export window shows the same
    /// summary for the queued job.
    var renderedAspects: [Aspect] {
        exportAspects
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


    // MARK: Import

    func openJSONPanel() {
        let panel = NSOpenPanel()
        panel.title = t("import.openPanel.title")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await openJSONAsync(url) }
        }
    }

    /// Empty-state shortcut: write the demo payload into Downloads and open
    /// it, so a first project does not require hand-writing JSON.
    func openSampleJSON() {
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("GadgetCut-sample.json")
        do {
            try Data(PickImportService.sampleJSON.utf8).write(to: url, options: .atomic)
            logger.info("Import", "[FEATURE] sample JSON · \(url.path)")
            Task { await openJSONAsync(url) }
        } catch {
            failImport(AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription))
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
            Task { await openJSONAsync(url) }
            return
        }
        let urls = panel.urls
        Task { await openRoundupAsync(urls: urls) }
    }

    /// File name order is the ranking. The local drafts are built immediately
    /// so the import screen can show a complete timeline; `대본 생성` can
    /// replace them with LLM drafts afterwards.
    nonisolated static func preloadRoundupPayloads(urls: [URL]) throws -> [PickPayload] {
        try urls.map { url in
            try PickImportService.decode(Data(contentsOf: url))
        }
    }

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
            reportRoundupLimit(sorted.count)
            return
        }
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        do {
            let payloads = try Self.preloadRoundupPayloads(urls: sorted)
            guard generation == openRequestGeneration else { return }
            applyRoundup(payloads: payloads, sorted: sorted)
        } catch let error as AppError {
            guard generation == openRequestGeneration else { return }
            handleRoundupFailure(error, sorted: sorted)
        } catch {
            guard generation == openRequestGeneration else { return }
            handleRoundupFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                sorted: sorted
            )
        }
    }

    /// Background-IO variant used by the file panels and drop handler.
    func openRoundupAsync(urls: [URL]) async {
        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        logger.info("Import", "[FEATURE] open roundup · \(sorted.count) files")
        guard sorted.count >= 2 else {
            if let url = sorted.first { await openJSONAsync(url) }
            return
        }
        guard sorted.count <= RoundupBuilder.maxProducts else {
            reportRoundupLimit(sorted.count)
            return
        }
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        do {
            let payloads = try await Task.detached(priority: .userInitiated) {
                try Self.preloadRoundupPayloads(urls: sorted)
            }.value
            guard generation == openRequestGeneration else { return }
            applyRoundup(payloads: payloads, sorted: sorted)
        } catch let error as AppError {
            guard generation == openRequestGeneration else { return }
            handleRoundupFailure(error, sorted: sorted)
        } catch {
            guard generation == openRequestGeneration else { return }
            handleRoundupFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                sorted: sorted
            )
        }
    }

    private func reportRoundupLimit(_ count: Int) {
        let error = AppError(
            .input,
            3,
            messageKey: "error.input.roundupLimit",
            detail: "\(count) files > \(RoundupBuilder.maxProducts)"
        )
        banner = error
        logger.error("Import", "\(error.code) \(error.detail)")
    }

    private func handleRoundupFailure(_ error: AppError, sorted: [URL]) {
        if project == nil { roundupURLs = sorted }
        failImport(error)
    }

    private func applyRoundup(payloads: [PickPayload], sorted: [URL]) {
        let report = RoundupBuilder.report(payloads: payloads, language: settingsStore.language)
        guard report.blockingError == nil else {
            if project == nil { roundupURLs = sorted }
            presentImportFailure(report.blockingError!, checks: report)
            return
        }

        // Validation passed; only now is detaching the open document safe.
        prepareForNewDocument()
        // Remember the file list so the retry button can try the same Top N.
        roundupURLs = sorted
        self.report = report

        let products = payloads.map { PickImportService.makeProduct(from: $0) }
        let drafts = products.map {
            scriptService.localDraft(product: $0, language: settingsStore.language)
        }
        var newProject = RoundupBuilder.project(
            products: products,
            drafts: drafts,
            language: settingsStore.language,
            stylePresetID: settingsStore.settings.stylePresetID,
            outputFolder: settingsStore.settings.outputFolder
        )
        // A new import keeps the ratio the user is currently working in.
        newProject.aspect = aspect
        project = newProject
        resetAspectTracking()
        sourceName = RoundupBuilder.sourceName(productCount: products.count, language: settingsStore.language)
        sourceURL = nil
        selectedImportProductID = products.first?.id
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        scriptPhase = .idle
        scriptProgress = nil
        scriptSource = nil
        step = .importStep
        logger.info("Import", "roundup assembled · \(products.count) products · \(newProject.scenes.count) scenes")
        startMediaResolution()
    }

    /// Retry button on the import error/check panel. Roundups remember their
    /// file list; gadgetcut_plan imports re-run the plan bridge; single Pick
    /// imports use the source file.
    func reloadSource() {
        if let sourcePlanURL {
            Task { await importShortsPlanAsync(from: sourcePlanURL) }
        } else if case .failed = importPhase, let pendingGadgetcutPlanURL {
            Task { await importShortsPlanAsync(from: pendingGadgetcutPlanURL) }
        } else if !roundupURLs.isEmpty {
            let urls = roundupURLs
            Task { await openRoundupAsync(urls: urls) }
        } else if let sourceURL {
            Task { await openJSONAsync(sourceURL) }
        }
    }

    enum JSONImportPreload {
        case plan
        case imported(data: Data, payload: PickPayload, validation: ImportReport, detectedPlan: URL?)
    }

    /// Reads and validates the Pick JSON plus nearby plan detection without
    /// touching the main actor. Errors map to the same codes the UI expects.
    nonisolated static func preloadJSON(at url: URL) throws -> JSONImportPreload {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription)
        }
        if isGadgetcutPlanData(data) {
            return .plan
        }
        let payload: PickPayload
        let validation: ImportReport
        do {
            payload = try PickImportService.decode(data)
            validation = PickImportService.validate(payload)
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription)
        }
        let detected = ShortsPlanImportService.detectPlan(in: url.deletingLastPathComponent())
        return .imported(data: data, payload: payload, validation: validation, detectedPlan: detected)
    }

    func openJSON(_ url: URL) {
        openRequestGeneration &+= 1
        do {
            let preload = try Self.preloadJSON(at: url)
            applyJSONImport(preload, url: url)
        } catch let error as AppError {
            handleOpenJSONFailure(error, url: url)
        } catch {
            handleOpenJSONFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                url: url
            )
        }
    }

    /// Background-IO variant used by drag/drop and the import panel.
    func openJSONAsync(_ url: URL) async {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        let barrier = jsonPreloadBarrier
        do {
            let preload = try await Task.detached(priority: .userInitiated) {
                let preload = try Self.preloadJSON(at: url)
                if let barrier { await barrier(url) }
                return preload
            }.value
            guard generation == openRequestGeneration else { return }
            applyJSONImport(preload, url: url)
        } catch let error as AppError {
            guard generation == openRequestGeneration else { return }
            handleOpenJSONFailure(error, url: url)
        } catch {
            guard generation == openRequestGeneration else { return }
            handleOpenJSONFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                url: url
            )
        }
    }

    private func applyJSONImport(_ preload: JSONImportPreload, url: URL) {
        switch preload {
        case .plan:
            // A plan picked through the generic JSON panel still follows the
            // bridge and waits for the explicit import click.
            queueGadgetcutPlan(url)
        case .imported(let data, let payload, let validation, let detectedPlan):
            logger.info("Import", "[FEATURE] open JSON · \(url.lastPathComponent)")
            guard validation.blockingError == nil else {
                presentImportFailure(
                    validation.blockingError!,
                    checks: validation,
                    sourceName: url.lastPathComponent,
                    sourceURL: url
                )
                return
            }
            // Validation passed; only now is detaching the open document safe.
            prepareForNewDocument()
            sourceName = url.lastPathComponent
            sourceURL = url
            sourcePickData = data
            report = validation
            hasSourcePick = true
            load(payload: payload)
            if let plan = detectedPlan {
                queueGadgetcutPlan(plan)
                logger.info("Import", "gadgetcut_plan detected · \(plan.lastPathComponent)")
            }
        }
    }

    private func handleOpenJSONFailure(_ error: AppError, url: URL) {
        if project == nil {
            sourceName = url.lastPathComponent
            sourceURL = url
        }
        failImport(error)
    }

    // MARK: gadgetcut_plan shorts_plan bridge

    nonisolated static func isGadgetcutPlanData(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (object["schema"] as? String) == ShortsPlanImportService.schemaValue
    }

    nonisolated static func isGadgetcutPlanFile(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        return isGadgetcutPlanData(data)
    }

    /// Manual entry: choose a `shorts_plan.json` without waiting for
    /// auto-detection. Wrong-schema files still go through plan validation so
    /// they fail with `E-IMP-PLAN-0001`.
    func openGadgetcutPlanPanel() {
        let panel = NSOpenPanel()
        panel.title = t("import.gadgetcut_plan.panelTitle")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            queueGadgetcutPlan(url)
        }
    }

    /// Queues a plan for the explicit "gadgetcut_plan import" click. Nothing is
    /// applied and no existing project is touched here.
    func queueGadgetcutPlan(_ url: URL) {
        pendingGadgetcutPlanURL = url
        attachGadgetcutReview = true
        banner = nil
    }

    /// True when the queued plan folder has a readable `plan_check.md` or
    /// `plan_review.md` to attach as reference text.
    var pendingGadgetcutReviewAvailable: Bool {
        guard let url = pendingGadgetcutPlanURL else { return false }
        return ShortsPlanImportService.reviewFileURL(in: url.deletingLastPathComponent()) != nil
    }

    var pendingGadgetcutReviewName: String? {
        guard let url = pendingGadgetcutPlanURL else { return nil }
        return ShortsPlanImportService.reviewFileURL(in: url.deletingLastPathComponent())?.lastPathComponent
    }

    /// Imports a gadgetcut_plan `shorts_plan.json`. Schema/parse/gate validation runs
    /// before `prepareForNewDocument()`, so a blocking `.error` never touches
    /// the open project or its file. Warnings are shown and the import goes on.
    struct ShortsPlanPreload {
        let plan: ShortsPlanPayload
        let pick: PickPayload?
        let pickData: Data?
        let validation: ImportReport
        let reviewText: String?
        let unusablePickRef: String?
    }

    nonisolated static func preloadShortsPlan(
        data: Data,
        name: String,
        folder: URL,
        includeReview: Bool
    ) throws -> ShortsPlanPreload {
        let plan: ShortsPlanPayload
        do {
            plan = try ShortsPlanImportService.decode(data)
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.shortsPlanInvalid(detail: "\(name): \(error.localizedDescription)")
        }
        // A readable `product.pickRef` auto-links. An unreadable or invalid
        // reference never blocks the plan: the UI only offers manual linking.
        var pick: PickPayload?
        var pickData: Data?
        var unusablePickRef: String?
        if let pickRef = plan.product?.pickRef,
           let pickURL = ShortsPlanImportService.resolvePickURL(pickRef, relativeTo: folder),
           let loaded = try? Data(contentsOf: pickURL),
           let decoded = try? PickImportService.decode(loaded),
           PickImportService.validate(decoded).blockingError == nil {
            pick = decoded
            pickData = loaded
        } else if let pickRef = plan.product?.pickRef,
                  !pickRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            unusablePickRef = pickRef
        }
        let validation = ShortsPlanImportService.validate(plan, pick: pick)
        let reviewText = validation.blockingError == nil && includeReview
            ? ShortsPlanImportService.loadReviewText(in: folder)
            : nil
        return ShortsPlanPreload(
            plan: plan,
            pick: pick,
            pickData: pickData,
            validation: validation,
            reviewText: reviewText,
            unusablePickRef: unusablePickRef
        )
    }

    func importShortsPlan(from url: URL) {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        logger.info("Import", "[FEATURE] import gadgetcut_plan · \(url.lastPathComponent)")
        let includeReview = attachGadgetcutReview
        do {
            let preload = try Self.preloadShortsPlan(
                data: try Data(contentsOf: url),
                name: url.lastPathComponent,
                folder: url.deletingLastPathComponent(),
                includeReview: includeReview
            )
            guard generation == openRequestGeneration else { return }
            applyShortsPlan(preload, sourceName: url.lastPathComponent, sourceURL: url)
        } catch let error as AppError {
            guard generation == openRequestGeneration else { return }
            presentGadgetcutPlanFailure(error, checks: nil)
        } catch {
            guard generation == openRequestGeneration else { return }
            presentGadgetcutPlanFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                checks: nil
            )
        }
    }

    /// Background-IO variant used by the import screen.
    func importShortsPlanAsync(from url: URL) async {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        logger.info("Import", "[FEATURE] import gadgetcut_plan · \(url.lastPathComponent)")
        let includeReview = attachGadgetcutReview
        do {
            let preload = try await Task.detached(priority: .userInitiated) {
                let data = try Data(contentsOf: url)
                return try Self.preloadShortsPlan(
                    data: data,
                    name: url.lastPathComponent,
                    folder: url.deletingLastPathComponent(),
                    includeReview: includeReview
                )
            }.value
            guard generation == openRequestGeneration else { return }
            applyShortsPlan(preload, sourceName: url.lastPathComponent, sourceURL: url)
        } catch let error as AppError {
            guard generation == openRequestGeneration else { return }
            presentGadgetcutPlanFailure(error, checks: nil)
        } catch {
            guard generation == openRequestGeneration else { return }
            presentGadgetcutPlanFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                checks: nil
            )
        }
    }

    func importShortsPlan(data: Data, sourceName name: String, sourceURL url: URL, folder: URL) {
        do {
            let preload = try Self.preloadShortsPlan(
                data: data,
                name: name,
                folder: folder,
                includeReview: attachGadgetcutReview
            )
            applyShortsPlan(preload, sourceName: name, sourceURL: url)
        } catch let error as AppError {
            presentGadgetcutPlanFailure(error, checks: nil)
        } catch {
            presentGadgetcutPlanFailure(
                AppError.shortsPlanInvalid(detail: "\(name): \(error.localizedDescription)"),
                checks: nil
            )
        }
    }

    private func applyShortsPlan(_ preload: ShortsPlanPreload, sourceName name: String, sourceURL url: URL) {
        if let pickRef = preload.unusablePickRef {
            logger.warn("Import", "gadgetcut_plan pickRef not usable · \(pickRef)")
        }
        let validation = preload.validation
        if let blocking = validation.blockingError {
            presentGadgetcutPlanFailure(blocking, checks: validation.checks)
            return
        }

        // Validation passed; only now is detaching the open document safe.
        prepareForNewDocument()

        var newProject = ShortsPlanImportService.makeProject(
            from: preload.plan,
            pick: preload.pick,
            reviewText: preload.reviewText
        )
        newProject.aspect = aspect
        newProject.stylePresetID = settingsStore.settings.stylePresetID
        newProject.subtitle.styles = [
            .landscape: .preset(settingsStore.settings.stylePresetID, aspect: .landscape),
            .portrait: .preset(settingsStore.settings.stylePresetID, aspect: .portrait)
        ]
        newProject.outputFolder = settingsStore.settings.outputFolder
        newProject.voiceProfileID = settingsStore.settings.activeVoiceProfileID
        applyIntroOutroDefaults(to: &newProject)

        project = newProject
        resetAspectTracking()
        sourceName = name
        sourceURL = url
        sourcePlanURL = url
        sourcePlan = preload.plan
        sourcePickData = preload.pickData
        hasSourcePick = preload.pickData != nil
        report = validation
        selectedImportProductID = newProject.products.first?.id
        selectedSceneID = newProject.scenes.first?.id
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        scriptPhase = .idle
        scriptProgress = nil
        scriptSource = nil
        step = .importStep
        logger.info("Import", "gadgetcut_plan loaded · \(newProject.scenes.count) scenes · hints \(newProject.scenes.filter { $0.mediaID != nil }.count) matched · pick \(preload.pick != nil ? "linked" : "none") · review \(preload.reviewText != nil ? "attached" : "none")")
        startMediaResolution()
    }

    /// Manual "Pick JSON 연결" for a plan imported without a readable
    /// `pickRef`. Remaps media only; scene text, timing and settings stay put.
    func openPickLinkPanel() {
        let panel = NSOpenPanel()
        panel.title = t("import.gadgetcut_plan.linkPick.panelTitle")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await linkPickJSONAsync(from: url) }
        }
    }

    func linkPickJSON(from url: URL) {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        logger.info("Import", "[FEATURE] link Pick JSON · \(url.lastPathComponent)")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            presentGadgetcutPlanFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                checks: nil
            )
            return
        }
        guard generation == openRequestGeneration else { return }
        linkPickJSON(data: data, sourceName: url.lastPathComponent, sourceURL: url)
    }

    func linkPickJSONAsync(from url: URL) async {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        logger.info("Import", "[FEATURE] link Pick JSON · \(url.lastPathComponent)")
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
            guard generation == openRequestGeneration else { return }
            linkPickJSON(data: data, sourceName: url.lastPathComponent, sourceURL: url)
        } catch {
            guard generation == openRequestGeneration else { return }
            presentGadgetcutPlanFailure(
                AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription),
                checks: nil
            )
        }
    }

    func linkPickJSON(data: Data, sourceName name: String, sourceURL url: URL) {
        guard var live = project, live.planSchema == ShortsPlanImportService.schemaValue else { return }
        let payload: PickPayload
        do {
            payload = try PickImportService.decode(data)
        } catch let error as AppError {
            presentGadgetcutPlanFailure(error, checks: nil)
            return
        } catch {
            presentGadgetcutPlanFailure(
                AppError(.input, 1, messageKey: "error.input.parse", detail: error.localizedDescription),
                checks: nil
            )
            return
        }
        let pickValidation = PickImportService.validate(payload)
        if let blocking = pickValidation.blockingError {
            presentGadgetcutPlanFailure(blocking, checks: pickValidation.checks)
            return
        }

        ShortsPlanImportService.applyPick(payload, to: &live)
        live.touch()
        project = live
        sourcePickData = data
        hasSourcePick = true
        sourceName = name
        sourceURL = url
        if let plan = sourcePlan {
            report = ShortsPlanImportService.validate(plan, pick: payload)
        }
        if let productID = live.products.first?.id {
            selectedImportProductID = productID
        }
        banner = nil
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        startMediaResolution()
        logger.info("Import", "gadgetcut_plan linked Pick · \(name) · \(live.scenes.count) scenes")
    }

    /// A failed import must leave any open project, report and source
    /// untouched. With no project open, mirror the normal failure panel.
    private func presentImportFailure(
        _ error: AppError,
        checks: ImportReport? = nil,
        sourceName name: String? = nil,
        sourceURL url: URL? = nil
    ) {
        banner = error
        logger.error("Import", "\(error.code) \(error.detail)")
        guard project == nil else { return }
        if let name { sourceName = name }
        if let url { sourceURL = url }
        if let checks {
            report = checks
        } else {
            report = nil
        }
        project = nil
        importPhase = .failed(error)
        step = .importStep
    }

    /// A failed plan import must leave any open project, report and source
    /// untouched. With no project open, mirror the normal failure panel.
    private func presentGadgetcutPlanFailure(_ error: AppError, checks: [ImportCheck]?) {
        let report = checks.map { ImportReport(checks: $0, blockingError: error) }
        presentImportFailure(error, checks: report)
    }

    func importClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            presentImportFailure(AppError(.input, 2, messageKey: "error.input.clipboard", detail: "Clipboard is empty"))
            return
        }
        let payload: PickPayload
        let validation: ImportReport
        do {
            payload = try PickImportService.decode(text: text)
            validation = PickImportService.validate(payload)
        } catch let error as AppError {
            presentImportFailure(error)
            return
        } catch {
            presentImportFailure(AppError(.input, 2, messageKey: "error.input.clipboard", detail: error.localizedDescription))
            return
        }
        if let blocking = validation.blockingError {
            presentImportFailure(blocking, checks: validation)
            return
        }

        // Validation passed; only now is detaching the open document safe.
        prepareForNewDocument()
        sourceName = t("import.source.clipboard")
        sourceURL = nil
        sourcePickData = text.data(using: .utf8)
        hasSourcePick = true
        load(payload: payload)
    }

    /// Entry point for payloads that did not come from a file (URL extraction).
    func importPayload(_ payload: PickPayload, name: String) {
        let validation = PickImportService.validate(payload)
        if let blocking = validation.blockingError {
            presentImportFailure(blocking, checks: validation)
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let encoded = try? encoder.encode(payload)
        // Validation passed; only now is detaching the open document safe.
        prepareForNewDocument()
        sourceName = name
        // No raw text exists for URL extraction; re-encode the validated
        // payload so "restart from source" still works for these projects.
        sourcePickData = encoded
        hasSourcePick = sourcePickData != nil
        load(payload: payload)
    }

    private func load(payload: PickPayload) {
        let validation = PickImportService.validate(payload)
        report = validation
        guard validation.blockingError == nil else {
            importPhase = .failed(validation.blockingError!)
            project = nil
            return
        }
        let product = PickImportService.makeProduct(from: payload)
        var newProject = PickImportService.makeProject(from: product)
        newProject.aspect = aspect
        newProject.stylePresetID = settingsStore.settings.stylePresetID
        newProject.subtitle.styles = [
            .landscape: .preset(settingsStore.settings.stylePresetID, aspect: .landscape),
            .portrait: .preset(settingsStore.settings.stylePresetID, aspect: .portrait)
        ]
        newProject.outputFolder = settingsStore.settings.outputFolder
        newProject.voiceProfileID = settingsStore.settings.activeVoiceProfileID
        // Intro/outro are channel-wide assets, not product data, so every new
        // project starts with the files chosen in Settings.
        applyIntroOutroDefaults(to: &newProject)
        project = newProject
        resetAspectTracking()
        roundupURLs = []
        selectedImportProductID = product.id
        sourceName = sourceName ?? payload.resolvedTitle
        importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
        scriptPhase = .idle
        scriptProgress = nil
        scriptSource = nil
        step = .importStep

        startMediaResolution()
    }

    /// Detaches the window from the document it shows now. The pending edit is
    /// flushed first, so opening another project never loses it.
    private func prepareForNewDocument() {
        pause()
        flushAutosave()
        autosaveStore.resetTarget()
        projectURL = nil
        project = nil
        resetTransientState()
        importPhase = .empty
    }

    /// State that belongs to one document, not to the window. Reusing these
    /// values after opening another project would show stale progress, report
    /// rows, or the previous roundup's file list.
    private func resetTransientState() {
        report = nil
        scriptPhase = .idle
        scriptProgress = nil
        scriptSource = nil
        translationPhase = .idle
        lastTokenUsage = nil
        rewritingSceneID = nil
        sourceName = nil
        sourceURL = nil
        sourcePickData = nil
        hasSourcePick = false
        roundupURLs = []
        sourcePlanURL = nil
        sourcePlan = nil
        pendingGadgetcutPlanURL = nil
        attachGadgetcutReview = true
        selectedSceneID = nil
        selectedMediaID = nil
        selectedImportProductID = nil
        playhead = 0
        exportAspectChoice = .current
        importGeneration += 1
        scriptGeneration += 1
        translationGeneration += 1
        mediaTask?.cancel()
        mediaTask = nil
        stopVoicePreview()
    }

    private func startMediaResolution() {
        importGeneration += 1
        let generation = importGeneration
        mediaTask?.cancel()
        mediaTask = Task { [weak self] in
            await self?.resolveMedia(generation: generation)
        }
    }

    private func resolveMedia(generation: Int) async {
        guard generation == importGeneration, let project else { return }
        let projectID = project.id
        let total = max(project.products.count, 1)
        importPhase = .loading(progress: 0.15, message: t("import.loading.media"))
        let allowDownload = settingsStore.settings.autoDownloadMedia
        let skipLowResolution = settingsStore.settings.skipLowResolution
        // The batch is planned before any file starts, so the panel can show
        // "images 3/12 · videos 1/2" from the first frame. It covers every
        // product in a roundup, matching the single import progress bar.
        let plan = mediaLibrary.downloadPlan(for: project.products.flatMap(\.media))
        let batch = mediaLibrary.beginBatch(plan: plan)
        defer {
            if let batch { mediaLibrary.endBatch(batch) }
        }
        logger.info("Import", "media plan · images \(plan.images) · videos \(plan.videos)")
        for (offset, product) in project.products.enumerated() {
            guard generation == importGeneration, !Task.isCancelled else { return }
            if total > 1 {
                let message = t("import.loading.mediaItem")
                    .replacingOccurrences(of: "{i}", with: "\(offset + 1)")
                    .replacingOccurrences(of: "{n}", with: "\(total)")
                let progress = 0.15 + 0.70 * Double(offset) / Double(total)
                importPhase = .loading(progress: progress, message: message)
            }
            let resolved = await mediaLibrary.resolveAll(
                product,
                allowDownload: allowDownload,
                skipLowResolution: skipLowResolution
            )
            guard generation == importGeneration, !Task.isCancelled else { return }
            guard var live = self.project, live.id == projectID,
                  let index = live.products.firstIndex(where: { $0.id == resolved.id }) else { continue }
            // Keep media the user selected while the download was running.
            for (mediaIndex, media) in live.products[index].media.enumerated() {
                guard let updated = resolved.media.first(where: { $0.id == media.id }) else { continue }
                var merged = updated
                merged.isSelected = (updated.isLowResolution && skipLowResolution) ? false : media.isSelected
                live.products[index].media[mediaIndex] = merged
            }
            self.project = live
        }
        guard generation == importGeneration else { return }
        importPhase = .loading(progress: 0.85, message: t("import.loading.checks"))
        refreshReportForMedia()
        guard generation == importGeneration else { return }
        importPhase = .ready
        selectedMediaID = importProduct?.primaryImage?.id
        let readyCount = self.project?.products.flatMap(\.media).filter { $0.status == .ready }.count ?? 0
        let mediaCount = self.project?.products.flatMap(\.media).count ?? 0
        logger.info("Import", "media ready · \(readyCount)/\(mediaCount) · lowRes \(self.project?.products.map(\.lowResolutionCount).reduce(0, +) ?? 0)")
    }

    /// Retries a single failed asset (usually a timed-out video) without
    /// re-importing the product. It runs through the same batch counters, so
    /// the panel and the tile percentage report real bytes.
    func retryMedia(_ assetID: UUID) {
        guard let project,
              let product = project.products.first(where: { $0.media.contains { $0.id == assetID } }),
              let asset = product.media.first(where: { $0.id == assetID }) else { return }
        guard let remote = asset.remoteURL, asset.status == .failed else { return }
        let plan = mediaLibrary.downloadPlan(for: [asset])
        let batch = mediaLibrary.beginBatch(plan: plan)
        let productID = product.id
        Task { [weak self] in
            guard let self else { return }
            let resolved = await self.mediaLibrary.resolve(asset)
            if let batch { self.mediaLibrary.endBatch(batch) }
            guard var live = self.project,
                  let productIndex = live.products.firstIndex(where: { $0.id == productID }),
                  let mediaIndex = live.products[productIndex].media.firstIndex(where: { $0.id == assetID }) else { return }
            var merged = resolved
            merged.isSelected = live.products[productIndex].media[mediaIndex].isSelected
            live.products[productIndex].media[mediaIndex] = merged
            self.project = live
            self.refreshReportForMedia()
            self.logger.info("Media", "retry \(remote) → \(merged.status == .ready ? "ready" : "failed")")
        }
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
        presentImportFailure(error)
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

    // MARK: Manual media

    /// File-picker twin of drag and drop on the 수집 screen. The gallery is not
    /// the only source any more: a picture from the listing body or from the
    /// brand's press kit can be added here.
    func pickMediaFiles(for productID: UUID) {
        let panel = NSOpenPanel()
        panel.title = t("import.media.add")
        panel.allowedContentTypes = [.image, .movie]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        addMedia(panel.urls.map(MediaAddition.file), to: productID)
    }

    /// Appends hand-added media to one product. Local files are copied into the
    /// cache, pictures are written from their bitmap, and picture links are
    /// fetched like a gallery file so a failed one keeps the tile and its 다시 받기.
    func addMedia(_ additions: [MediaAddition], to productID: UUID) {
        guard !additions.isEmpty, var project,
              let productIndex = project.products.firstIndex(where: { $0.id == productID }) else { return }
        var media = project.products[productIndex].media
        // The same file dropped twice must not produce two tiles.
        var knownNames = Set(media.map(\.fileName).filter { !$0.isEmpty })
        var knownRemote = Set(media.compactMap(\.remoteURL))
        var rejected: [String] = []
        var appended: [MediaAsset] = []
        var pendingRemote: [MediaAsset] = []

        for addition in additions {
            switch addition {
            case .file(let url):
                guard MediaLibrary.isSupportedFile(url) else {
                    rejected.append(url.lastPathComponent)
                    continue
                }
                guard !knownNames.contains(url.lastPathComponent) else { continue }
                do {
                    let asset = try mediaLibrary.importFile(at: url)
                    knownNames.insert(asset.fileName)
                    appended.append(asset)
                } catch {
                    rejected.append(url.lastPathComponent)
                }
            case .image(let data):
                do {
                    let asset = try mediaLibrary.importImageData(data)
                    guard !knownNames.contains(asset.fileName) else { continue }
                    knownNames.insert(asset.fileName)
                    appended.append(asset)
                } catch {
                    rejected.append("image")
                }
            case .remote(let url):
                let remote = url.absoluteString
                guard !knownRemote.contains(remote) else { continue }
                knownRemote.insert(remote)
                var asset = MediaAsset(kind: MediaKind.detect(url: url))
                asset.remoteURL = remote
                asset.fileName = url.lastPathComponent
                asset.status = .pending
                pendingRemote.append(asset)
            }
        }

        guard !appended.isEmpty || !pendingRemote.isEmpty || !rejected.isEmpty else { return }
        if !appended.isEmpty || !pendingRemote.isEmpty {
            media.append(contentsOf: appended)
            media.append(contentsOf: pendingRemote)
            project.products[productIndex].media = media
            project.touch()
            self.project = project
            refreshReportForMedia()
            selectedMediaID = (appended + pendingRemote).first?.id
            logger.info("Import", "manual media · \(appended.count) file(s) · \(pendingRemote.count) url(s) · \(media.count) total")
        }
        if !rejected.isEmpty {
            banner = AppError(.asset, 3, messageKey: "error.asset.manual", detail: rejected.joined(separator: ", "))
        }
        // Links are fetched outside the batch, so one slow host cannot hold the
        // grid; each tile reports its own progress and failure.
        for asset in pendingRemote {
            Task { [weak self] in
                guard let self else { return }
                let resolved = await self.mediaLibrary.resolve(asset)
                guard var live = self.project,
                      let index = live.products.firstIndex(where: { $0.id == productID }),
                      let mediaIndex = live.products[index].media.firstIndex(where: { $0.id == asset.id }) else { return }
                var merged = resolved
                merged.isSelected = true
                live.products[index].media[mediaIndex] = merged
                self.project = live
                self.refreshReportForMedia()
                if merged.status == .failed {
                    self.banner = AppError(.asset, 3, messageKey: "error.asset.manual", detail: asset.remoteURL ?? "")
                }
            }
        }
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

    /// "Keep my edits" answer on the import screen: only the media selection
    /// changed, so the script, subtitles and trims stay exactly as they were.
    /// Scenes that lost their source are re-pointed at a still-selected one.
    func keepEditsAndOpenCompose() {
        guard var project else { return }
        project.scenes = SceneMediaSync.resync(scenes: project.scenes, products: project.products)
        project.touch()
        self.project = project
        if selectedSceneID == nil { selectedSceneID = project.scenes.first?.id }
        step = .compose
        logger.info("Script", "[FEATURE] keep edits · scenes=\(project.scenes.count)")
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
        scriptGeneration += 1
        let generation = scriptGeneration
        scriptPhase = .generating
        logger.info("Script", "[FEATURE] generate · source=\(useAI ? "llm" : "local") · products=\(current.products.count)")
        if current.products.count > 1 {
            await generateRoundupScript(products: current.products, useAI: useAI, generation: generation)
            return
        }
        guard let product = current.product else { return }
        let startedAt = Date()
        scriptProgress = makeScriptProgress(for: product, index: 0, count: 1, useAI: useAI, startedAt: startedAt)
        do {
            let result: ScriptService.Result
            if useAI {
                result = try await scriptService.generate(
                    product: product,
                    settings: settingsStore.settings,
                    apiKey: settingsStore.apiKey,
                    language: settingsStore.language,
                    onStage: { [weak self] stage in
                        guard let self, self.scriptGeneration == generation else { return }
                        self.scriptProgress?.stage = stage
                    }
                )
                ScriptTimingStore.record(
                    seconds: Date().timeIntervalSince(startedAt),
                    for: settingsStore.settings.llmModel
                )
            } else {
                result = ScriptService.Result(
                    draft: scriptService.localDraft(product: product, language: settingsStore.language),
                    source: .local,
                    usage: nil
                )
            }
            guard generation == scriptGeneration else { return }
            apply(draft: result.draft, source: result.source, usage: result.usage)
        } catch let error as AppError {
            guard generation == scriptGeneration else { return }
            scriptProgress = nil
            scriptPhase = .failed(error)
            banner = error
            logger.error("Script", "\(error.code) \(error.detail)")
        } catch {
            guard generation == scriptGeneration else { return }
            scriptProgress = nil
            let appError = AppError(.net, 1, messageKey: "error.net.llm", detail: error.localizedDescription)
            scriptPhase = .failed(appError)
            banner = appError
        }
    }

    /// Snapshot for the generating screen: real pipeline stages, the facts the
    /// draft is built from and a per-model time estimate.
    private func makeScriptProgress(
        for product: Product,
        index: Int,
        count: Int,
        useAI: Bool,
        startedAt: Date = Date()
    ) -> ScriptProgress {
        let model = settingsStore.settings.llmModel
        let timing = ScriptTimingStore.expectedSeconds(for: model)
        return ScriptProgress(
            productName: product.source.resolvedTitle,
            productIndex: index,
            productCount: count,
            summaryBeats: NarrationText.summaryBeats(product.source.aiSummary, limit: NarrationText.beatLimit).map(\.line),
            modelName: model,
            expectedSeconds: timing.seconds,
            hasMeasuredTiming: timing.measured,
            usedAI: useAI,
            startedAt: startedAt
        )
    }

    func useLocalDraft() async {
        await generateScript(useAI: false)
    }

    /// One LLM request per product, sequentially so a roundup never fires a
    /// burst of parallel calls. A product whose request fails keeps its local
    /// draft instead of aborting the whole shoot.
    private func generateRoundupScript(products: [Product], useAI: Bool, generation: Int) async {
        var drafts: [ScriptDraft] = []
        var usedLLM = false
        var usage: ScriptService.TokenUsage?
        for (index, product) in products.enumerated() {
            guard generation == scriptGeneration, !Task.isCancelled else { return }
            let beats = NarrationText.summaryBeats(product.source.aiSummary, limit: NarrationText.beatLimit).map(\.line)
            if index == 0 {
                scriptProgress = makeScriptProgress(
                    for: product,
                    index: index,
                    count: products.count,
                    useAI: useAI
                )
            } else {
                scriptProgress?.nextProduct(
                    name: product.source.resolvedTitle,
                    index: index,
                    beats: beats
                )
            }
            if useAI {
                let startedAt = Date()
                do {
                    let result = try await scriptService.generate(
                        product: product,
                        settings: settingsStore.settings,
                        apiKey: settingsStore.apiKey,
                        language: settingsStore.language,
                        onStage: { [weak self] stage in
                            guard let self, self.scriptGeneration == generation else { return }
                            self.scriptProgress?.stage = stage
                        }
                    )
                    if result.source == .llm {
                        ScriptTimingStore.record(
                            seconds: Date().timeIntervalSince(startedAt),
                            for: settingsStore.settings.llmModel
                        )
                    }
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

        guard generation == scriptGeneration,
              var live = self.project, live.products.count == products.count else {
            return
        }
        let scenes = RoundupBuilder.scenes(products: live.products, drafts: drafts, language: settingsStore.language)
        live.scenes = SceneMediaSync.merge(fresh: scenes, previous: live.scenes, products: live.products)
        live.touch()
        self.project = live
        selectedSceneID = scenes.first?.id
        scriptProgress = nil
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
        let merged = SceneMediaSync.merge(fresh: newScenes, previous: project.scenes, products: project.products)
        project.scenes = merged
        if project.title.isEmpty || project.title == "Untitled product" {
            project.title = draft.title
        }
        var variants = VariantSet()
        variants.hooks = draft.hookVariants ?? []
        variants.ctas = draft.ctaVariants ?? []
        if variants.hooks.isEmpty, let hook = newScenes.first(where: { $0.effectiveRole == .hook }) {
            variants.hooks = [hook.text]
        }
        if variants.ctas.isEmpty, let cta = newScenes.first(where: { $0.effectiveRole == .cta }) {
            variants.ctas = [cta.text]
        }
        project.variants = variants
        if variants.hasVariants {
            project = project.applyingVariant(hookIndex: 0, ctaIndex: 0)
        }
        project.touch()
        self.project = project
        selectedSceneID = newScenes.first?.id
        scriptProgress = nil
        scriptPhase = .idle
        scriptSource = source == .llm ? .llm : .local
        lastTokenUsage = usage
        playhead = 0
        step = .compose
        logger.info("Script", "applied \(newScenes.count) scenes · source=\(source.rawValue) · hooks=\(variants.hooks.count) ctas=\(variants.ctas.count)")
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
        let projectID = current.id
        let sentText = scene.text
        rewritingSceneID = id
        defer {
            // A new document or another rewrite may own this flag by now.
            if rewritingSceneID == id { rewritingSceneID = nil }
        }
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
        // scene while the request was in flight. A scene whose text changed in
        // the meantime keeps the newer wording instead of being overwritten.
        guard var live = self.project,
              live.id == projectID,
              let liveIndex = live.scenes.firstIndex(where: { $0.id == id }),
              live.scenes[liveIndex].text == sentText else { return }
        live.scenes[liveIndex].text = result.rewrite.text
        live.scenes[liveIndex].subtitle = result.rewrite.subtitle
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

    /// `nil` means "follow the app-wide active voice", so switching the active
    /// profile in Settings also changes projects that never picked one.
    func updateProjectVoiceProfile(_ id: UUID?) {
        guard var project else { return }
        guard project.voiceProfileID != id else { return }
        project.voiceProfileID = id
        project.touch()
        self.project = project
    }

    var voiceProfiles: [VoiceProfile] {
        settingsStore.settings.voiceProfiles
    }

    var activeVoiceProfileID: UUID? {
        settingsStore.settings.activeVoiceProfileID
    }

    func updateSceneText(_ id: UUID, text: String) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        let previous = project.scenes[index]
        let capped = String(text.prefix(NarrationText.scriptLimit))
        project.scenes[index].text = capped
        // The caption follows the script unless it was typed by hand.
        let autoCaption = previous.subtitle == nil
            || previous.subtitle == NarrationText.caption(for: previous.text)
        if autoCaption {
            project.scenes[index].subtitle = NarrationText.caption(for: capped)
        }
        if project.scenes[index].duration <= 0 {
            project.scenes[index].duration = project.scenes[index].estimatedDuration
        }
        project.syncVariantText(for: id)
        project.touch()
        self.project = project
    }

    func updateSceneSubtitle(_ id: UUID, subtitle: String) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        project.scenes[index].subtitle = trimmed.isEmpty
            ? NarrationText.caption(for: project.scenes[index].text)
            : String(trimmed.prefix(NarrationText.captionLimit))
        project.touch()
        self.project = project
    }

    // MARK: Translation

    /// Translates every spoken scene and swaps the narration for the
    /// translation. The previous wording stays in `originalText`.
    func translateScenes(to target: TranslationService.Target) async {
        guard let current = project else { return }
        let projectID = current.id
        let scenes = current.scenes
        guard !scenes.isEmpty else { return }
        translationGeneration += 1
        let generation = translationGeneration
        // Remember what was sent so a scene the user edits while the request
        // is running is not overwritten by an older translation.
        let sentText = Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, $0.text) })
        translationPhase = .translating
        do {
            let translations = try await translationHandler(
                scenes,
                target,
                settingsStore.settings,
                settingsStore.apiKey
            )
            guard generation == translationGeneration else { return }
            guard var live = self.project, live.id == projectID else {
                // The document changed while the request was running; the old
                // translation is dropped and the new document is not "translating".
                translationPhase = .idle
                return
            }
            guard !translations.isEmpty else {
                translationPhase = .idle
                return
            }
            var applied = 0
            for (id, text) in translations {
                guard let index = live.scenes.firstIndex(where: { $0.id == id }) else { continue }
                guard live.scenes[index].text == sentText[id] else { continue }
                if live.scenes[index].originalText == nil {
                    live.scenes[index].originalText = live.scenes[index].text
                }
                live.scenes[index].text = String(text.prefix(NarrationText.scriptLimit))
                live.scenes[index].subtitle = NarrationText.caption(
                    for: live.scenes[index].text
                )
                live.scenes[index].duration = live.scenes[index].estimatedDuration
                applied += 1
            }
            if applied > 0 {
                live.translationTarget = target.rawValue
                live.touch()
                self.project = live
            }
            translationPhase = .idle
            logger.info("Translate", "\(applied) scenes → \(target.rawValue)")
        } catch {
            guard generation == translationGeneration else { return }
            guard self.project?.id == projectID else {
                translationPhase = .idle
                return
            }
            translationPhase = .failed((error as? AppError)?.detail ?? error.localizedDescription)
            logger.warn("Translate", "failed: \(error.localizedDescription)")
        }
    }

    /// Puts one scene back to the wording it had before the translation.
    func revertSceneTranslation(_ id: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        guard let original = project.scenes[index].originalText else { return }
        project.scenes[index].text = original
        project.scenes[index].subtitle = NarrationText.caption(for: original)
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
            project.scenes[index].subtitle = NarrationText.caption(for: original)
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
        // Keep the narrative role in step with the layout choice. A role that
        // has no matching kind (proof) is cleared so the scene behaves as a
        // normal feature again.
        switch kind {
        case .hook: project.scenes[index].role = .hook
        case .feature: project.scenes[index].role = project.scenes[index].role == .proof ? nil : .feature
        case .price: project.scenes[index].role = .price
        case .cta: project.scenes[index].role = .cta
        case .intro: project.scenes[index].role = .intro
        case .outro: project.scenes[index].role = .outro
        }
        project.touch()
        self.project = project
    }

    // MARK: gadgetcut_plan manual apply (reference data never auto-overwrites)

    /// Applies a gadgetcut_plan hook variant to the hook scene and selects it. Timing,
    /// media and every other scene stay untouched.
    func applyGadgetcutHook(at index: Int) {
        guard var project, let variants = project.variants,
              variants.hooks.indices.contains(index),
              let sceneIndex = project.scenes.firstIndex(where: { $0.effectiveRole == .hook }) else { return }
        let text = String(variants.hooks[index].prefix(NarrationText.scriptLimit))
        project.variants?.selectedHook = index
        project.scenes[sceneIndex].text = text
        project.scenes[sceneIndex].subtitle = NarrationText.caption(for: text)
        project.scenes[sceneIndex].duration = project.scenes[sceneIndex].estimatedDuration
        project.touch()
        self.project = project
    }

    /// Applies a gadgetcut_plan CTA variant to the CTA scene and selects it.
    func applyGadgetcutCTA(at index: Int) {
        guard var project, let variants = project.variants,
              variants.ctas.indices.contains(index),
              let sceneIndex = project.scenes.firstIndex(where: { $0.effectiveRole == .cta }) else { return }
        let text = String(variants.ctas[index].prefix(NarrationText.scriptLimit))
        project.variants?.selectedCTA = index
        project.scenes[sceneIndex].text = text
        project.scenes[sceneIndex].subtitle = NarrationText.caption(for: text)
        project.scenes[sceneIndex].duration = project.scenes[sceneIndex].estimatedDuration
        project.touch()
        self.project = project
    }

    /// Applies one gadgetcut_plan thumbnail copy candidate to the headline of a design.
    /// Every other layer, position and design stays untouched.
    func applyGadgetcutThumbnailCopy(at index: Int, to designIndex: Int) {
        guard let project, let copies = project.thumbnailCopy,
              copies.indices.contains(index) else { return }
        var designs = thumbnailDesigns
        guard designs.indices.contains(designIndex) else { return }
        designs[designIndex].headline = copies[index]
        updateThumbnailDesigns(designs)
        logger.info("Thumbnail", "gadgetcut_plan copy applied · \(index + 1) → design \(designIndex + 1)")
    }

    /// Adds one gadgetcut_plan description point to the export description draft. The
    /// generated description keeps its existing block order; only the selected
    /// points are inserted before the chapters.
    func applyGadgetcutDescriptionPoint(at index: Int) {
        guard var project, let points = project.descriptionPoints,
              points.indices.contains(index) else { return }
        var selected = project.descriptionDraftPoints ?? []
        let point = points[index]
        guard !selected.contains(point) else { return }
        selected.append(point)
        project.descriptionDraftPoints = selected
        project.touch()
        self.project = project
    }

    func removeGadgetcutDescriptionPoint(at index: Int) {
        guard var project, let points = project.descriptionPoints,
              points.indices.contains(index),
              var selected = project.descriptionDraftPoints else { return }
        selected.removeAll { $0 == points[index] }
        project.descriptionDraftPoints = selected.isEmpty ? nil : selected
        project.touch()
        self.project = project
    }

    func isGadgetcutDescriptionPointSelected(at index: Int) -> Bool {
        guard let project, let points = project.descriptionPoints,
              points.indices.contains(index) else { return false }
        return project.descriptionDraftPoints?.contains(points[index]) ?? false
    }

    /// Review attachment is chosen before the queued plan is imported.
    func setGadgetcutReviewAttached(_ attached: Bool) {
        attachGadgetcutReview = attached
    }

    /// Chooses an information layout for one scene. `nil` restores the plain
    /// subtitle/banner pass.
    func updateSceneLayout(_ id: UUID, layout: SceneLayout?) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].layout = layout
        project.touch()
        self.project = project
    }

    /// Switches the hook or CTA wording inside the current cut. The scene list
    /// is not regenerated, so timing and media choices stay put.
    func selectVariant(hookIndex: Int? = nil, ctaIndex: Int? = nil) {
        guard var project else { return }
        project.selectVariant(hookIndex: hookIndex, ctaIndex: ctaIndex)
        project.touch()
        self.project = project
        if let hookIndex, let scene = project.scenes.first(where: { $0.effectiveRole == .hook }) {
            selectedSceneID = scene.id
            logger.info("Script", "variant · hook H\(hookIndex + 1)")
        } else if let ctaIndex, let scene = project.scenes.first(where: { $0.effectiveRole == .cta }) {
            selectedSceneID = scene.id
            logger.info("Script", "variant · CTA C\(ctaIndex + 1)")
        }
    }

    func setExportAllVariants(_ enabled: Bool) {
        guard var project, var variants = project.variants else { return }
        variants.exportAllCombinations = enabled
        project.variants = variants
        project.touch()
        self.project = project
        logger.info("Export", "all variants \(enabled ? "on" : "off") · \(variants.combinations.count) combination(s)")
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
        // Putting the same clip in consecutive scenes should not replay the same
        // seconds. Continue where the earlier scene using this clip stopped.
        project.scenes[index].mediaStart = continuationStart(
            for: mediaID,
            before: index,
            scenes: project.scenes,
            asset: mediaAsset(mediaID, in: project)
        )
        // Picking a skipped source here makes it part of the project selection,
        // so later re-syncs and script edits keep treating it as available.
        for productIndex in project.products.indices {
            if let mediaIndex = project.products[productIndex].media.firstIndex(where: { $0.id == mediaID }) {
                project.products[productIndex].media[mediaIndex].isSelected = true
            }
        }
        project.touch()
        self.project = project
    }

    /// Re-uses the clip from where the previous scene using it ended. Returns
    /// nil when the clip is new to this scene list, so it starts at 0.
    private func continuationStart(
        for mediaID: UUID,
        before index: Int,
        scenes: [Scene],
        asset: MediaAsset?
    ) -> Double? {
        guard let asset, asset.kind == .video, asset.duration > 0 else { return nil }
        guard let previous = scenes[..<index].last(where: { $0.mediaID == mediaID }) else { return nil }
        let start = previous.clampedMediaStart(for: asset) + previous.duration
        let limit = scenes[index].maxMediaStart(for: asset)
        return min(start, limit).rounded(toPlaces: 2)
    }

    /// Jumps this scene to the end of the previous scene that uses the same clip.
    func continueMediaFromPrevious(_ id: UUID) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }),
              let mediaID = project.scenes[index].mediaID,
              let asset = mediaAsset(mediaID, in: project),
              let previous = project.scenes[..<index].last(where: { $0.mediaID == mediaID })
        else { return }
        let start = previous.clampedMediaStart(for: asset) + previous.duration
        project.scenes[index].mediaStart = min(start, project.scenes[index].maxMediaStart(for: asset)).rounded(toPlaces: 2)
        project.touch()
        self.project = project
    }

    private func mediaAsset(_ mediaID: UUID, in project: Project) -> MediaAsset? {
        if let asset = project.products.compactMap({ product in
            product.media.first(where: { $0.id == mediaID })
        }).first {
            return asset
        }
        return project.product?.media.first(where: { $0.id == mediaID })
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

    func updateSceneFillsFrame(_ id: UUID, fills: Bool) {
        guard var project, let index = project.scenes.firstIndex(where: { $0.id == id }) else { return }
        project.scenes[index].fillsFrame = fills
        project.touch()
        self.project = project
    }

    func applyFillsFrameToAllProductScenes(_ fills: Bool) {
        guard var project else { return }
        var changed = false
        for index in project.scenes.indices {
            let kind = project.scenes[index].kind
            guard kind != .intro, kind != .outro else { continue }
            if project.scenes[index].fillsFrameValue != fills {
                project.scenes[index].fillsFrame = fills
                changed = true
            }
        }
        guard changed else { return }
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

    /// The ratio the current one can copy edits into.
    var otherAspect: Aspect {
        aspect == .landscape ? .portrait : .landscape
    }

    /// Replaces the other ratio's scenes, intro/outro and BGM with the live
    /// film. Scene text, media, trims and layout therefore carry over; the
    /// current ratio keeps its own content and subtitle placement.
    func applyCurrentEditsToOtherAspect() {
        guard var project else { return }
        let target = otherAspect
        project.applyLiveContent(to: target)
        project.touch()
        self.project = project
        logger.info("Aspect", "copy \(aspect.rawValue) → \(target.rawValue) · \(project.scenes.count) scenes")
    }

    func setStylePreset(_ id: String) {
        guard var project else { return }
        project.stylePresetID = id
        for ratio in Aspect.allCases {
            project.subtitle.setStyle(.preset(id, aspect: ratio), for: ratio)
        }
        applyDefaultOverlay(for: StylePreset.named(id), to: &project)
        project.touch()
        self.project = project
        settingsStore.settings.stylePresetID = id
    }

    /// Switches the video graphics package without touching the caption style.
    /// The banner preset needs the default price line to match the reference;
    /// a user-edited line is preserved.
    func setOverlayStyle(_ style: OverlayStyle) {
        guard var project else { return }
        var overlay = project.overlay ?? OverlaySettings.minimalDefault
        overlay.style = style
        if style == .banner {
            overlay.showsCounter = false
            if overlay.priceTemplate == "{price}" {
                overlay.priceTemplate = t("overlay.banner.priceTemplate")
            }
        } else {
            overlay.showsCounter = true
        }
        project.overlay = overlay
        project.touch()
        self.project = project
    }

    func updateOverlay(_ mutate: (inout OverlaySettings) -> Void) {
        guard var project else { return }
        var overlay = project.overlay ?? OverlaySettings.minimalDefault
        mutate(&overlay)
        project.overlay = overlay
        project.touch()
        self.project = project
    }

    private func applyDefaultOverlay(for preset: StylePreset, to project: inout Project) {
        var overlay = project.overlay ?? OverlaySettings.minimalDefault
        overlay.style = preset.defaultOverlay
        if preset.defaultOverlay == .banner {
            overlay.showsCounter = false
            if overlay.priceTemplate == "{price}" {
                overlay.priceTemplate = t("overlay.banner.priceTemplate")
            }
        } else {
            overlay.showsCounter = true
        }
        project.overlay = overlay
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

    // MARK: Transition SFX

    private func mutateSFX(_ change: (inout TransitionSFXSettings) -> Void) {
        guard var project else { return }
        var sfx = project.sfx ?? TransitionSFXSettings()
        change(&sfx)
        sfx.volumeDB = sfx.clampedVolumeDB
        sfx.intensity = sfx.clampedIntensity
        project.sfx = sfx
        project.touch()
        self.project = project
    }

    func setSFXStyle(_ style: SFXStyle) {
        mutateSFX { $0.style = style }
        logger.info("Audio", "SFX style · \(style.rawValue)")
    }

    func setSFXCustomPath(_ path: String?) {
        mutateSFX { $0.customPath = path }
        logger.info("Audio", path == nil ? "SFX custom cleared" : "SFX custom set")
    }

    func setSFXVolume(_ db: Double) {
        mutateSFX { $0.volumeDB = db }
    }

    func setSFXIntensity(_ value: Double) {
        mutateSFX { $0.intensity = value }
    }

    func setBeatSnap(_ enabled: Bool) {
        mutateSFX { $0.beatSnap = enabled }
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

    // MARK: Intro/outro defaults

    /// File picked in Settings for this ratio. A stale path is skipped instead
    /// of attaching an unreadable asset to every new project.
    func defaultIntroOutroAsset(aspect: Aspect, isIntro: Bool) -> MediaAsset? {
        let path = settingsStore.settings.introOutroPath(for: aspect, isIntro: isIntro)
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        return MediaAsset.fromFile(URL(fileURLWithPath: path))
    }

    func hasIntroOutroDefaults(for aspect: Aspect) -> Bool {
        defaultIntroOutroAsset(aspect: aspect, isIntro: true) != nil
            || defaultIntroOutroAsset(aspect: aspect, isIntro: false) != nil
    }

    /// Writes the Settings files into both ratio slots: the active ratio in the
    /// live fields, the other ratio in its own snapshot. Empty or missing
    /// Settings slots leave that project slot alone.
    @discardableResult
    func applyIntroOutroDefaults(to project: inout Project) -> Bool {
        var changed = false
        for ratio in Aspect.allCases {
            let intro = defaultIntroOutroAsset(aspect: ratio, isIntro: true)
            let outro = defaultIntroOutroAsset(aspect: ratio, isIntro: false)
            guard intro != nil || outro != nil else { continue }
            if ratio == project.aspect {
                if let intro { project.intro = intro }
                if let outro { project.outro = outro }
            } else {
                var content = project.aspectContents?[ratio.rawValue] ?? project.liveContent
                if let intro { content.intro = intro }
                if let outro { content.outro = outro }
                var contents = project.aspectContents ?? [:]
                contents[ratio.rawValue] = content
                project.aspectContents = contents
            }
            changed = true
        }
        return changed
    }

    /// Settings button: replaces both ratios' intro/outro in the open project
    /// while keeping its scenes. Returns whether anything was written.
    @discardableResult
    func applyIntroOutroDefaultsToCurrentProject() -> Bool {
        guard var project, applyIntroOutroDefaults(to: &project) else { return false }
        project.touch()
        self.project = project
        logger.info("Media", "intro/outro defaults applied to current project")
        return true
    }

    // MARK: Playback

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard !isExporting, !scenes.isEmpty else { return }
        let start = playhead >= timeline.totalDuration - 0.05 ? 0 : playhead
        startPlayback(from: start, sceneID: nil)
    }

    /// Plays only `sceneID`, from its start to its end, then pauses. This is
    /// the "preview this scene" transport; the project-level play button still
    /// starts from the current playhead and continues through every scene.
    func playScene(_ sceneID: UUID) {
        guard !isExporting,
              let timed = timeline.scenes.first(where: { $0.scene.id == sceneID }) else { return }
        startPlayback(from: timed.start, sceneID: sceneID)
    }

    func pause() {
        isPlaying = false
        playbackTimer?.invalidate()
        playbackTimer = nil
        playbackLimit = nil
        scenePreviewID = nil
        stopVoicePlayback()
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
            voicePlayer?.currentTime = min(playhead, max((voicePlayer?.duration ?? 0) - 0.01, 0))
        }
        if let current = timeline.scene(at: playhead) {
            selectedSceneID = current.scene.id
        }
    }

    // MARK: Voice preview

    /// Prepares the narration track before the picture moves. A cache hit goes
    /// straight to playback; a miss keeps the playhead still and shows the
    /// "preparing voice" state, so a preview never opens with silent seconds
    /// that are really just an unfinished voice track.
    private func startPlayback(from time: Double, sceneID: UUID?) {
        pause()
        let plan = timeline
        let startTime = min(max(time, 0), plan.totalDuration)
        playhead = startTime
        scenePreviewID = sceneID
        if let sceneID, let timed = plan.scenes.first(where: { $0.scene.id == sceneID }) {
            selectedSceneID = timed.scene.id
        }

        let configuration = voiceConfiguration
        let key = VoicePreviewMixer.trackKey(
            timeline: plan,
            configuration: configuration,
            tts: previewTTS
        )

        voiceGeneration += 1
        let generation = voiceGeneration
        voicePrepareTask?.cancel()
        voicePrepareTask = nil
        voicePlayer?.stop()
        voicePlayer = nil

        if let track = voiceTrack, track.key == key,
           FileManager.default.fileExists(atPath: track.url.path) {
            isPreparingVoicePreview = false
            adopt(track, from: plan, at: startTime)
            return
        }

        isPreparingVoicePreview = true
        voicePrepareTask = Task { [weak self] in
            guard let self else { return }
            do {
                let track = try await VoicePreviewMixer.makeTrack(
                    timeline: plan,
                    configuration: configuration,
                    tts: self.previewTTS,
                    key: key
                )
                guard !Task.isCancelled, self.voiceGeneration == generation else { return }
                self.isPreparingVoicePreview = false
                guard let track else {
                    self.logger.warn("Preview", "voice track unavailable · playing without narration")
                    self.beginPlayback(at: startTime, track: nil)
                    return
                }
                self.voiceTrack = track
                self.adopt(track, from: plan, at: startTime)
            } catch is CancellationError {
                guard self.voiceGeneration == generation else { return }
                self.isPreparingVoicePreview = false
            } catch {
                guard self.voiceGeneration == generation else { return }
                self.isPreparingVoicePreview = false
                self.logger.warn("Preview", "voice prepare failed · \(error.localizedDescription)")
                self.beginPlayback(at: startTime, track: nil)
            }
        }
    }

    /// Switches the transport to the measured film lengths the narration track
    /// was mixed at, then starts from the same story position the caller asked
    /// for. Without this the picture would drift against the voice whenever a
    /// sentence runs longer or shorter than the editor's estimate.
    private func adopt(_ track: VoicePreviewMixer.Track, from plan: Timeline, at time: Double) {
        if let project {
            previewTimeline = track.timeline
            previewTimelineSignature = PreviewTimeline.signature(
                project: project,
                settings: settingsStore.settings,
                language: settingsStore.language
            )
        }
        beginPlayback(at: Self.storyPosition(time, from: plan, to: track.timeline), track: track)
    }

    /// Keeps the offset inside the same scene when scene lengths change.
    static func storyPosition(_ time: Double, from old: Timeline, to new: Timeline) -> Double {
        guard let timed = old.scene(at: time) else { return 0 }
        let offset = max(0, time - timed.start)
        guard let match = new.scenes.first(where: { $0.scene.id == timed.scene.id }) else {
            return min(time, new.totalDuration)
        }
        return min(match.start + offset, max(match.end - 0.001, match.start))
    }

    private func beginPlayback(at time: Double, track: VoicePreviewMixer.Track?) {
        playhead = min(max(time, 0), timeline.totalDuration)
        // Scene preview stops at the measured end of that scene.
        if let scenePreviewID,
           let timed = timeline.scenes.first(where: { $0.scene.id == scenePreviewID }) {
            playbackLimit = timed.end
        }
        playbackBase = playhead
        playbackStartedAt = Date()
        isPlaying = true
        startPlaybackTimer()
        if let track { playVoiceTrack(track) }
    }

    private func playVoiceTrack(_ track: VoicePreviewMixer.Track) {
        do {
            let player = try AVAudioPlayer(contentsOf: track.url)
            player.prepareToPlay()
            player.currentTime = min(playhead, max(player.duration - 0.01, 0))
            guard player.play() else { return }
            voicePlayer = player
            voiceTrack = track
        } catch {
            logger.warn("Preview", "voice playback failed · \(error.localizedDescription)")
        }
    }

    private func stopVoicePlayback() {
        voiceGeneration += 1
        voicePrepareTask?.cancel()
        voicePrepareTask = nil
        isPreparingVoicePreview = false
        voicePlayer?.stop()
        voicePlayer = nil
    }

    // MARK: Project store

    /// Writes the pending edit immediately instead of waiting for the 1.5 s
    /// debounce. Called when the window closes or the app terminates.
    func flushAutosave() {
        drainAutosaveWrites()
        guard let project else { return }
        guard !project.scenes.isEmpty || projectURL != nil else { return }
        let written = autosaveStore.write(project)
        if written {
            saveState = .saved(Date())
            logger.info("Store", "autosave flushed · \(project.scenes.count) scenes")
        } else {
            saveState = .failed
            logger.warn("Store", "autosave flush failed · \(project.scenes.count) scenes")
        }
    }

    /// Saves the project. Once it lives in the library, saving again just
    /// writes to the same package. Packaging copies media files, so the write
    /// runs off the main thread; the UI follows `saveState`.
    func saveProject() {
        guard let project else { return }
        guard savingProjectID != project.id else { return }
        let target: URL
        if let projectURL {
            target = projectURL
        } else {
            let panel = NSSavePanel()
            panel.title = t("project.save.title")
            panel.nameFieldStringValue = "\(library.sanitize(project.title)).gadgetcut"
            panel.allowedContentTypes = [.gadgetCutProject]
            panel.directoryURL = library.root
            guard panel.runModal() == .OK, let url = panel.url else { return }
            target = url
        }
        drainAutosaveWrites()
        saveState = .saving
        let snapshot = project
        let pickData = sourcePickData
        let autosave = autosaveStore
        savingProjectID = project.id
        Task.detached(priority: .userInitiated) { [weak self] in
            let outcome: Result<Void, Error>
            do {
                // A fresh store keeps its JSON encoder/decoder off the main actor.
                try ProjectStore().save(snapshot, to: target, sourcePick: pickData)
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.savingProjectID == snapshot.id {
                    self.savingProjectID = nil
                }
                switch outcome {
                case .success:
                    // A save that finishes after the window switched documents
                    // still updates the library, but must not retarget the new one.
                    if self.project?.id == snapshot.id {
                        self.projectURL = target
                        autosave.setTarget(target.appendingPathComponent("autosave.json"))
                        // Keep both copies in step so reopening cannot prefer a
                        // stale autosave snapshot over the file just saved.
                        _ = autosave.write(snapshot)
                        self.saveState = .saved(Date())
                        self.flashSaveToast(self.t("common.saveToast"))
                    }
                    self.logger.info("Store", "saved \(target.lastPathComponent)")
                    NotificationCenter.default.post(name: .projectLibraryChanged, object: nil)
                case .failure(let error):
                    if self.project?.id == snapshot.id {
                        self.saveState = .failed
                        let appError = AppError(.store, 1, messageKey: "error.store.project", detail: error.localizedDescription)
                        self.banner = appError
                    }
                    self.logger.error("Store", "\(error.localizedDescription)")
                }
            }
        }
    }

    /// Brief confirmation for an explicit save, so File > Save never looks
    /// like it did nothing.
    private func flashSaveToast(_ text: String) {
        saveToast = text
        saveToastTask?.cancel()
        saveToastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self?.saveToast = nil
        }
    }

    func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.title = t("project.open.title")
        panel.allowedContentTypes = [.gadgetCutProject]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.directoryURL = library.root
        if panel.runModal() == .OK, let url = panel.url {
            Task { await openProjectAsync(from: url) }
        }
    }

    /// Opens a saved project package in this window.
    func openProject(from url: URL) {
        openRequestGeneration &+= 1
        do {
            let packageRoot = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
            let loaded = try projectStore.load(from: url)
            let sourcePick = projectStore.sourcePickData(in: packageRoot)
            applyOpenedProject(loaded, sourcePickData: sourcePick, url: url)
        } catch {
            presentOpenProjectFailure(error)
        }
    }

    /// Background-IO variant used by windows and the library. A slower open
    /// that finishes after a newer one is discarded instead of overwriting it.
    func openProjectAsync(from url: URL) async {
        openRequestGeneration &+= 1
        let generation = openRequestGeneration
        let store = projectStore
        let packageRoot = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let loaded = try store.load(from: url)
                let sourcePick = store.sourcePickData(in: packageRoot)
                return (loaded, sourcePick)
            }.value
            guard generation == openRequestGeneration else { return }
            applyOpenedProject(result.0, sourcePickData: result.1, url: url)
        } catch {
            guard generation == openRequestGeneration else { return }
            presentOpenProjectFailure(error)
        }
    }

    private func applyOpenedProject(_ loaded: Project, sourcePickData pick: Data?, url: URL) {
        // Only flush once the new package actually opened; a broken file
        // must not throw away the document this window is showing.
        flushAutosave()
        resetTransientState()
        sourcePickData = pick
        hasSourcePick = pick != nil
        project = loaded
        // The saved ratio is part of the document: the live fields already
        // belong to it, so this assignment must not snapshot anything.
        isRestoringAspect = true
        aspect = loaded.aspect
        isRestoringAspect = false
        resetAspectTracking()
        projectURL = url
        step = .compose
        selectedSceneID = loaded.scenes.first?.id
        selectedImportProductID = loaded.product?.id
        importPhase = .ready
        sourceName = url.deletingPathExtension().lastPathComponent
        autosaveStore.setTarget(url.appendingPathComponent("autosave.json"))
        logger.info("Store", "opened \(url.lastPathComponent) · \(loaded.scenes.count) scenes · \(loaded.products.count) products · \(loaded.aspect.label)")
    }

    private func presentOpenProjectFailure(_ error: Error) {
        let appError = AppError(.store, 1, messageKey: "error.store.project", detail: error.localizedDescription)
        banner = appError
        logger.error("Store", "\(appError.code) \(error.localizedDescription)")
    }

    // MARK: Restart from source

    /// Enabled when the package still carries the Pick JSON it came from.
    var canRestartFromSource: Bool {
        hasSourcePick && project != nil
    }

    /// Destructive, so it asks once. Menu commands and the import panel both
    /// route through here.
    func requestRestartFromSource() {
        guard canRestartFromSource else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t("project.restartSource.confirmTitle")
        alert.informativeText = t("project.restartSource.confirmBody")
        alert.addButton(withTitle: t("project.restartSource.confirm"))
        alert.addButton(withTitle: t("common.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        restartFromSource()
    }

    /// Rebuilds the document from its import JSON: products, scene list, and
    /// local draft are new, while media already on disk (package `media/` or
    /// the download cache) is reused by remote URL. Only files that are gone
    /// are downloaded again.
    func restartFromSource() {
        guard let current = project else { return }
        let package = projectURL
        guard let data = sourcePickData ?? package.flatMap({ projectStore.sourcePickData(in: $0) }) else { return }
        do {
            let payload = try PickImportService.decode(data)
            let validation = PickImportService.validate(payload)
            guard validation.blockingError == nil else {
                report = validation
                importPhase = .failed(validation.blockingError!)
                return
            }

            let reusable = Self.mediaByRemoteURL(current)
            var product = PickImportService.makeProduct(from: payload)
            var reused = 0
            for index in product.media.indices {
                guard let remote = product.media[index].remoteURL,
                      let old = reusable[remote],
                      let path = old.localPath,
                      FileManager.default.fileExists(atPath: path) else { continue }
                product.media[index].localPath = path
                product.media[index].pixelWidth = old.pixelWidth
                product.media[index].pixelHeight = old.pixelHeight
                product.media[index].duration = old.duration
                product.media[index].status = .ready
                reused += 1
            }

            var rebuilt = PickImportService.makeProject(from: product)
            rebuilt.aspect = current.aspect
            rebuilt.stylePresetID = current.stylePresetID
            rebuilt.subtitle = current.subtitle
            rebuilt.outputFolder = current.outputFolder
            rebuilt.voiceProfileID = current.voiceProfileID
            applyIntroOutroDefaults(to: &rebuilt)

            // `resetTransientState` clears the source label; this document keeps
            // the same origin, so put it back.
            let previousName = sourceName
            let previousURL = sourceURL
            pause()
            flushAutosave()
            resetTransientState()
            sourceName = previousName ?? payload.resolvedTitle
            sourceURL = previousURL
            sourcePickData = data
            hasSourcePick = true
            project = rebuilt
            isRestoringAspect = true
            aspect = rebuilt.aspect
            isRestoringAspect = false
            resetAspectTracking()
            projectURL = package
            if let package {
                autosaveStore.setTarget(package.appendingPathComponent("autosave.json"))
            } else {
                autosaveStore.resetTarget()
            }
            report = validation
            selectedImportProductID = product.id
            step = .importStep
            importPhase = .loading(progress: 0.05, message: t("import.loading.parse"))
            scriptPhase = .idle
            scriptProgress = nil
            scriptSource = nil
            selectedSceneID = nil
            selectedMediaID = nil
            startMediaResolution()
            logger.info("Import", "restarted from source · \(product.media.count) media · \(reused) reused")
        } catch let error as AppError {
            failImport(error)
        } catch {
            failImport(AppError(.input, 1, messageKey: "error.input.read", detail: error.localizedDescription))
        }
    }

    /// First asset wins when the same remote URL appears twice, so a reused
    /// path is always one that was already resolved.
    private static func mediaByRemoteURL(_ project: Project) -> [String: MediaAsset] {
        var map: [String: MediaAsset] = [:]
        for media in project.products.flatMap(\.media) {
            guard let remote = media.remoteURL, map[remote] == nil else { continue }
            map[remote] = media
        }
        return map
    }

    // MARK: Ratio content

    /// Copy-on-write ratio switch.
    ///
    /// The live scenes/intro/outro/BGM always belong to `aspect`. When the
    /// outgoing ratio changed since it was entered, its content is snapshotted
    /// under that ratio. The entering ratio restores its own snapshot when it
    /// has one; otherwise it inherits the live content, which is how a fresh
    /// project fills both sizes from one script.
    private func switchAspect(from old: Aspect) {
        guard var project else {
            resetAspectTracking()
            return
        }
        if aspectEntryRatio == old,
           let entry = aspectEntryContent,
           project.liveContent != entry {
            var contents = project.aspectContents ?? [:]
            contents[old.rawValue] = project.liveContent
            // The entering ratio had no snapshot, so its last content is the
            // shared baseline from before this ratio diverged. Persist that
            // baseline instead of letting the outgoing edits leak into it.
            if contents[aspect.rawValue] == nil {
                contents[aspect.rawValue] = entry
            }
            project.aspectContents = contents
            logger.info("Aspect", "snapshot \(old.rawValue) · \(project.scenes.count) scenes")
        }
        if let content = project.aspectContents?[aspect.rawValue] {
            project.apply(content)
            logger.info("Aspect", "restore \(aspect.rawValue) · \(content.scenes.count) scenes")
        }
        project.aspect = aspect
        self.project = project
        aspectEntryRatio = aspect
        aspectEntryContent = project.liveContent
    }

    /// Marks the current live content as the baseline for the active ratio.
    /// Called after creating or opening a document so the first switch only
    /// snapshots real edits.
    private func resetAspectTracking() {
        aspectEntryRatio = project?.aspect
        aspectEntryContent = project?.liveContent
    }

    // MARK: Thumbnail studio

    /// Designs for the current cut. Projects saved before the studio existed
    /// fall back to the three starter variants generated from product data.
    var thumbnailDesigns: [ThumbnailDesign] {
        guard let project else { return [] }
        if let designs = project.thumbnailDesigns, !designs.isEmpty { return designs }
        return defaultThumbnailDesigns(for: project)
    }

    /// Returns the designs and writes the generated starters into the project
    /// on first open, so Export and the studio always share one source.
    @discardableResult
    func ensureThumbnailDesigns() -> [ThumbnailDesign] {
        guard let project else { return [] }
        if let designs = project.thumbnailDesigns, !designs.isEmpty { return designs }
        let designs = defaultThumbnailDesigns(for: project)
        updateThumbnailDesigns(designs)
        return designs
    }

    func defaultThumbnailDesigns(for project: Project) -> [ThumbnailDesign] {
        let product = project.product
        let hookScene = project.scenes.first { $0.effectiveRole == .hook }
        return ThumbnailDesign.defaultSet(
            title: product?.source.title ?? project.title,
            hook: hookScene?.text,
            price: product?.source.priceText ?? "",
            features: product?.source.features ?? [],
            brand: product?.source.brand ?? settingsStore.settings.channelName,
            backgroundPath: product?.primaryImage?.localPath,
            newLabel: t("thumbnail.label.new"),
            dealLabel: t("thumbnail.label.deal"),
            pickLabel: product?.source.brand ?? t("thumbnail.label.pick")
        )
    }

    func updateThumbnailDesigns(_ designs: [ThumbnailDesign]) {
        guard var project else { return }
        project.thumbnailDesigns = designs.isEmpty ? nil : designs
        project.touch()
        self.project = project
    }

    func resetThumbnailDesigns() {
        guard let project else { return }
        updateThumbnailDesigns(defaultThumbnailDesigns(for: project))
        logger.info("Thumbnail", "designs reset · 3 variants")
    }

    // MARK: Export

    /// Hands the project to the app-wide export queue. The document window
    /// stays usable while the export runs.
    func startExport() {
        guard canExport, let project else { return }
        let aspects = exportAspects
        guard !aspects.isEmpty else { return }
        let settings = settingsStore.settings
        let language = settingsStore.language
        if let variants = project.variants,
           variants.exportAllCombinations,
           variants.combinations.count > 1 {
            for combo in variants.combinations {
                let label = variants.label(hookIndex: combo.hook, ctaIndex: combo.cta)
                var copy = project.applyingVariant(hookIndex: combo.hook, ctaIndex: combo.cta)
                copy.exportLabel = label
                exportCoordinator.enqueue(
                    project: copy,
                    projectURL: projectURL,
                    aspects: aspects,
                    settings: settings,
                    language: language,
                    variantLabel: label
                )
            }
            logger.info("Export", "queued variant batch · \(variants.combinations.count) cuts · \(project.title)")
            return
        }
        exportCoordinator.enqueue(
            project: project,
            projectURL: projectURL,
            aspects: aspects,
            settings: settings,
            language: language
        )
        logger.info("Export", "queued · \(project.scenes.count) scenes · \(project.title) · \(aspects.map(\.label).joined(separator: "+"))")
    }


    func dismissBanner() {
        banner = nil
    }

    func resetToEmpty() {
        pause()
        drainAutosaveWrites()
        resetTransientState()
        project = nil
        projectURL = nil
        autosaveStore.clear()
        autosaveStore.resetTarget()
        importPhase = .empty
        step = .importStep
        aspect = .landscape
    }
}

// MARK: - Bundle helpers

extension Bundle {
    var shortVersion: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }
}

// MARK: - UTType

extension UTType {
    static var gadgetCutProject: UTType {
        UTType(exportedAs: "com.borasarang.GadgetCut.project", conformingTo: .package)
    }
}
