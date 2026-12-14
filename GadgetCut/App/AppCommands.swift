import AppKit
import SwiftUI

// MARK: - Focused document

/// Lets menu commands act on the document window that has focus instead of
/// whichever window was opened last.
struct DocumentSessionKey: FocusedValueKey {
    typealias Value = AppModel
}

extension FocusedValues {
    var documentSession: AppModel? {
        get { self[DocumentSessionKey.self] }
        set { self[DocumentSessionKey.self] = newValue }
    }
}

// MARK: - AppCommands

struct AppCommands: Commands {
    @ObservedObject var app: AppState
    @FocusedValue(\.documentSession) private var focusedSession
    @Environment(\.openWindow) private var openWindow

    /// The document window the user is working in. Menu commands never fall
    /// back to a background document: pressing ⌘S in the library or export
    /// window must not silently overwrite another project.
    private var session: AppModel? {
        focusedSession
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(app.t("menu.openJSON")) {
                openWindow(value: ProjectRef.new(UUID()))
            }
            .keyboardShortcut("o", modifiers: .command)

            Button(app.t("menu.openProject")) {
                openProjectPanel()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])

            Button(app.t("menu.library")) {
                openWindow(id: "library")
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button(app.t("menu.saveProject")) {
                session?.saveProject()
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(session?.project == nil)
        }

        CommandGroup(after: .saveItem) {
            Divider()
            Button(app.t("menu.generateScript")) {
                guard let session else { return }
                Task { await session.generateScript(useAI: !app.settingsStore.apiKey.isEmpty) }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(session?.product == nil)

            Button(app.t("menu.export")) {
                session?.startExport()
                openWindow(id: "export")
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(!(session?.canExport ?? false))

            Button(exportQueueTitle) {
                openWindow(id: "export")
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])

            Divider()
            Button(app.t("menu.restartSource")) {
                session?.requestRestartFromSource()
            }
            .disabled(!(session?.canRestartFromSource ?? false))

            Button(app.t("menu.closeProject")) {
                session?.resetToEmpty()
            }
            .disabled(session?.project == nil)
        }

        CommandMenu(app.t("menu.debug")) {
            Button(app.t("menu.showDebug")) {
                openWindow(id: "debug")
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Button(app.t("menu.clearLog")) {
                DebugLogger.shared.clear()
            }

            Divider()
            Button(app.t("menu.revealLog")) {
                NSWorkspace.shared.activateFileViewerSelecting([DebugLogger.logFileURL])
            }
        }
    }

    /// Menu title for the export queue. The active count shows up in the menu
    /// bar itself, so an export that outlives its document window is still
    /// discoverable without opening anything.
    private var exportQueueTitle: String {
        let count = app.activeExportCount
        guard count > 0 else { return app.t("menu.exportWindow") }
        return app.t("menu.exportWindowActive")
            .replacingOccurrences(of: "{n}", with: "\(count)")
    }

    /// Opens a saved project in its own document window.
    private func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.title = app.t("project.open.title")
        panel.allowedContentTypes = [.gadgetCutProject]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.directoryURL = app.library.root
        if panel.runModal() == .OK, let url = panel.url {
            if let session = app.session(forProject: url) {
                session.window?.makeKeyAndOrderFront(nil)
                app.activate(session)
            } else {
                openWindow(value: ProjectRef.open(url))
            }
        }
    }
}
