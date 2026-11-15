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

    /// Weak list of the open document sessions.
    private var sessions: [WeakBox<AppModel>] = []
    private var cancellables = Set<AnyCancellable>()

    init(
        settingsStore: SettingsStore = .shared,
        mediaLibrary: MediaLibrary = .shared,
        exportCoordinator: ExportCoordinator? = nil
    ) {
        self.settingsStore = settingsStore
        self.mediaLibrary = mediaLibrary
        self.exportCoordinator = exportCoordinator ?? ExportCoordinator(tts: tts)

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
        sessions.removeAll { $0.value == nil }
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
        activeSession = model
    }

    /// How many document windows are open.
    var openSessionCount: Int {
        sessions.removeAll { $0.value == nil }
        return sessions.count
    }
}

/// Minimal weak reference holder so the state does not keep windows alive.
final class WeakBox<T: AnyObject> {
    weak var value: T?

    init(_ value: T) {
        self.value = value
    }
}
