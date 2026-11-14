import AppKit
import SwiftUI

@main
struct GadgetCutApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 740)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(model.t("menu.openJSON")) {
                    model.openJSONPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(model.t("menu.openProject")) {
                    model.openProjectPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .saveItem) {
                Button(model.t("menu.saveProject")) {
                    model.saveProject()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.project == nil)
            }

            CommandGroup(after: .saveItem) {
                Divider()
                Button(model.t("menu.generateScript")) {
                    Task { await model.generateScript(useAI: !model.settingsStore.apiKey.isEmpty) }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.product == nil)

                Button(model.t("menu.export")) {
                    model.startExport()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!model.canExport)

                Button(model.t("menu.batchExport")) {
                    openWindow(id: "batch")
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!model.canExport)

                Divider()
                Button(model.t("menu.closeProject")) {
                    model.resetToEmpty()
                }
                .disabled(model.project == nil)
            }

            CommandMenu(model.t("menu.debug")) {
                Button(model.t("menu.showDebug")) {
                    openWindow(id: "debug")
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button(model.t("menu.clearLog")) {
                    DebugLogger.shared.clear()
                }

                Divider()
                Button(model.t("menu.revealLog")) {
                    NSWorkspace.shared.activateFileViewerSelecting([DebugLogger.logFileURL])
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .frame(width: 660, height: 540)
        }

        Window(model.t("debug.window"), id: "debug") {
            DebugPanel()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 780, height: 480)
        .windowResizability(.contentMinSize)

        Window(model.t("batch.window"), id: "batch") {
            BatchExportView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 720, height: 520)
        .windowResizability(.contentMinSize)
    }
}
