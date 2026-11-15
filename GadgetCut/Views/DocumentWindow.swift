import SwiftUI

// MARK: - DocumentWindow

/// One project per window. The window owns its own `AppModel`, so several
/// projects can be open and edited at the same time.
struct DocumentWindow: View {
    @EnvironmentObject private var app: AppState
    @StateObject private var model: AppModel
    private let ref: ProjectRef?

    init(ref: ProjectRef?, app: AppState) {
        self.ref = ref
        _model = StateObject(wrappedValue: AppModel(
            settingsStore: app.settingsStore,
            mediaLibrary: app.mediaLibrary,
            scriptService: ScriptService(),
            projectStore: ProjectStore(),
            exportCoordinator: app.exportCoordinator,
            library: app.library,
            tts: app.tts
        ))
    }

    var body: some View {
        RootView()
            .environmentObject(model)
            .environmentObject(app)
            .focusedSceneValue(\.documentSession, model)
            .onAppear {
                app.register(model)
                openIfNeeded()
            }
            .onDisappear {
                app.unregister(model)
            }
    }

    private func openIfNeeded() {
        guard let ref, case .open(let url) = ref else { return }
        model.openProject(from: url)
    }
}
