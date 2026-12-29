import AppKit
import SwiftUI

// MARK: - DocumentWindow

/// One project per window. The window owns its own `AppModel`, so several
/// projects can be open and edited at the same time.
struct DocumentWindow: View {
    @EnvironmentObject private var app: AppState
    @StateObject private var model: AppModel
    private let ref: ProjectRef?
    /// The value this window already applied. `onAppear` can run more than
    /// once when SwiftUI re-inserts the view; reloading the package each time
    /// would silently discard unsaved edits.
    @State private var openedRef: ProjectRef?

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
            .background(WindowReader { window in
                model.window = window
            })
            .onAppear {
                app.register(model)
                openIfNeeded()
            }
            .onChange(of: ref) { _, _ in
                openIfNeeded()
            }
            .onDisappear {
                // Closing the window must not lose the last edit while the
                // 1.5 s autosave debounce is still waiting.
                model.flushAutosave()
                app.unregister(model)
            }
    }

    private func openIfNeeded() {
        guard let ref, openedRef != ref else { return }
        openedRef = ref
        if case .open(let url) = ref {
            Task { await model.openProjectAsync(from: url) }
        }
    }
}

// MARK: - WindowReader

/// Reports the `NSWindow` that hosts a SwiftUI view. `AppState` uses it to map
/// focus and close notifications back to the owning `AppModel`.
private struct WindowReader: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? WindowReaderView else { return }
        view.onChange = onChange
        view.report()
    }

    private final class WindowReaderView: NSView {
        var onChange: ((NSWindow?) -> Void)?
        private weak var reportedWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        func report() {
            guard reportedWindow !== window else { return }
            reportedWindow = window
            onChange?(window)
        }
    }
}
