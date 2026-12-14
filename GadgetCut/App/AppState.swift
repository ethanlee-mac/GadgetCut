import AppKit
import Combine
import Foundation

// MARK: - AppState

/// App-wide state that every window shares: settings, the media cache, the
/// project library and the export queue.
///
/// Document windows own an `AppModel` each (one project per window). Anything
/// that must be the same everywhere lives here instead.
@MainActor
final class AppState: ObservableObject {
    let settingsStore: SettingsStore
    let mediaLibrary: MediaLibrary
    let exportCoordinator: ExportCoordinator
    let logger = DebugLogger.shared
    /// One voice service for the whole app: the local model is kept warm and
    /// only one copy of it is in memory.
    let tts = TTSService()

    /// The document window the user touched last. The debug panel shows it.
    @Published private(set) var activeSession: AppModel?

    /// The export that finished most recently. The progress banner clears the
    /// moment the queue goes idle, so the library keeps this job around for a
    /// short while to offer a "finished" banner (and a way back to the queue).
    @Published private(set) var recentFinishedExport: ExportCoordinator.Job?

    /// Weak list of the open document sessions.
    private var sessions: [WeakBox<AppModel>] = []
    private var cancellables = Set<AnyCancellable>()
    private let recentExportRetention: TimeInterval
    private var recentExportClearTask: Task<Void, Never>?
    private var lastKnownJobStates: [UUID: ExportCoordinator.Job.State] = [:]

    init(
        settingsStore: SettingsStore? = nil,
        mediaLibrary: MediaLibrary? = nil,
        exportCoordinator: ExportCoordinator? = nil,
        recentExportRetention: TimeInterval = 12
    ) {
        let settingsStore = settingsStore ?? .shared
        let mediaLibrary = mediaLibrary ?? .shared
        self.settingsStore = settingsStore
        self.mediaLibrary = mediaLibrary
        self.exportCoordinator = exportCoordinator ?? ExportCoordinator(tts: tts)
        self.recentExportRetention = recentExportRetention

        // Log the running build as soon as the app starts, before any project
        // window opens. Without this, a launch that only shows the library
        // leaves no trace and the user cannot tell which copy is running.
        logger.info("App", "GadgetCut \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber)) launched · lang=\(settingsStore.language.resolvedCode) · path=\(Bundle.main.bundlePath)")

        // Nested observable objects: forward so windows refresh when settings
        // or the export queue change.
        for publisher in [
            settingsStore.objectWillChange.eraseToAnyPublisher(),
            self.exportCoordinator.objectWillChange.eraseToAnyPublisher()
        ] {
            publisher
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }

        // The Dock icon keeps showing export progress even when every window
        // is closed or hidden behind another app. It clears when the queue is
        // idle so the badge never becomes permanent noise.
        self.exportCoordinator.$jobs
            .sink { [weak self] jobs in
                let running = jobs.first { $0.state == .running }
                let pending = jobs.filter { !$0.isFinished }.count
                DispatchQueue.main.async {
                    if let running {
                        NSApp.dockTile.badgeLabel = "\(Int((running.progress * 100).rounded()))%"
                    } else if pending > 0 {
                        NSApp.dockTile.badgeLabel = "\(pending)"
                    } else {
                        NSApp.dockTile.badgeLabel = nil
                    }
                    self?.noteFinishedExports(jobs)
                }
            }
            .store(in: &cancellables)

        // Keep `activeSession` in sync with the frontmost document window, and
        // flush its debounced autosave before the window goes away.
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] note in
                guard let self,
                      let window = note.object as? NSWindow,
                      let session = self.session(hosting: window) else { return }
                self.activeSession = session
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)
            .sink { [weak self] note in
                guard let self,
                      let window = note.object as? NSWindow,
                      let session = self.session(hosting: window) else { return }
                session.flushAutosave()
                self.unregister(session)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                self?.sessions.compactMap(\.value).forEach { $0.flushAutosave() }
            }
            .store(in: &cancellables)
    }

    /// The managed folder that holds every project.
    var library: ProjectLibrary {
        ProjectLibrary(root: URL(fileURLWithPath: settingsStore.settings.libraryPath))
    }

    // MARK: Localization

    func t(_ key: String) -> String {
        settingsStore.t(key)
    }

    func localizedError(_ error: AppError) -> String {
        t(error.messageKey)
    }

    /// Voice settings as configured, without a project override.
    var voiceConfiguration: TTSService.Configuration {
        TTSService.configuration(settings: settingsStore.settings, language: settingsStore.language)
    }

    // MARK: Sessions

    func register(_ model: AppModel) {
        pruneSessions()
        guard !sessions.contains(where: { $0.value === model }) else { return }
        sessions.append(WeakBox(model))
        activeSession = model
    }

    func unregister(_ model: AppModel) {
        sessions.removeAll { $0.value === model || $0.value == nil }
        if activeSession === model {
            activeSession = sessions.compactMap(\.value).last
        }
    }

    /// Called when a document window becomes the front one.
    func activate(_ model: AppModel) {
        pruneSessions()
        activeSession = model
    }

    /// The document window that has this package open, if any.
    func session(forProject url: URL) -> AppModel? {
        let target = url.standardizedFileURL
        return sessions.compactMap(\.value).first { session in
            session.projectURL?.standardizedFileURL == target
        }
    }

    /// True when a document window currently has this package open.
    func isProjectOpen(_ url: URL) -> Bool {
        session(forProject: url) != nil
    }

    /// True while this package is queued or rendering. Renaming or trashing it
    /// would break the export's absolute media paths.
    func isProjectExporting(_ url: URL) -> Bool {
        let target = url.standardizedFileURL
        return exportCoordinator.jobs.contains { job in
            job.projectURL?.standardizedFileURL == target && !job.isFinished
        }
    }

    /// How many document windows are open.
    var openSessionCount: Int {
        sessions.compactMap(\.value).count
    }

    // MARK: Export activity

    /// The export the user needs to see right now: the running job, otherwise
    /// the first queued one. Global surfaces (the library banner, the menu and
    /// the Dock badge) read this so an export stays visible after its document
    /// window is closed.
    var activeExportJob: ExportCoordinator.Job? {
        exportCoordinator.currentJob
            ?? exportCoordinator.jobs.first { $0.state == .queued }
    }

    /// Jobs that are still queued or running.
    var activeExportCount: Int {
        exportCoordinator.jobs.filter { !$0.isFinished }.count
    }

    /// Remembers the newest job that just finished. Job snapshots arrive on
    /// every progress tick, so the previous-state map tells a real finish
    /// apart from a job that was already done (e.g. after `clearFinished` or a
    /// relaunch that surfaces history).
    private func noteFinishedExports(_ jobs: [ExportCoordinator.Job]) {
        let states = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0.state) })
        let previous = lastKnownJobStates
        lastKnownJobStates = states

        guard var finished = jobs.filter(\.isFinished).max(by: {
            ($0.finishedAt ?? .distantPast) < ($1.finishedAt ?? .distantPast)
        }) else { return }
        if previous[finished.id]?.isFinished == true { return }
        // `@Published` fires while the state is being set, one line before the
        // coordinator stamps `finishedAt`. Read the live job so a fresh finish
        // isn't mistaken for restored history.
        if let live = exportCoordinator.jobs.first(where: { $0.id == finished.id }) {
            finished = live
        }
        // Only react to a finish that happened just now, not to old history
        // restored with the window.
        guard let at = finished.finishedAt, Date().timeIntervalSince(at) < 30 else { return }

        recentFinishedExport = finished
        scheduleRecentExportClear()
    }

    private func scheduleRecentExportClear() {
        recentExportClearTask?.cancel()
        let retention = recentExportRetention
        recentExportClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(retention * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.recentFinishedExport = nil
        }
    }

    private func session(hosting window: NSWindow) -> AppModel? {
        sessions.compactMap(\.value).first { $0.window === window }
    }

    private func pruneSessions() {
        sessions.removeAll { $0.value == nil }
    }
}

/// Minimal weak reference holder so the state does not keep windows alive.
final class WeakBox<T: AnyObject> {
    weak var value: T?

    init(_ value: T) {
        self.value = value
    }
}
