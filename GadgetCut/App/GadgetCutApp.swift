import AppKit
import SwiftUI

@main
struct GadgetCutApp: App {
    @StateObject private var app = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some SwiftUI.Scene {
        // The library is the home screen: it lists every project and opens the
        // document windows.
        WindowGroup(id: "library") {
            LibraryView()
                .environmentObject(app)
        }
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 940, height: 620)

        // One window per project. Nothing opens at launch; the library does.
        WindowGroup(for: ProjectRef.self) { $ref in
            DocumentWindow(ref: ref, app: app)
                .environmentObject(app)
        }
        .defaultLaunchBehavior(.suppressed)
        .defaultSize(width: 1280, height: 800)
        .windowStyle(.hiddenTitleBar)

        // The export queue runs outside the document windows.
        Window(app.t("export.window.title"), id: "export") {
            ExportWindow()
                .environmentObject(app)
        }
        .defaultLaunchBehavior(.suppressed)
        .defaultSize(width: 720, height: 560)
        .windowResizability(.contentMinSize)

        Window(app.t("debug.window"), id: "debug") {
            DebugPanel()
                .environmentObject(app)
                .preferredColorScheme(.dark)
        }
        .defaultLaunchBehavior(.suppressed)
        .defaultSize(width: 780, height: 480)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
                .environmentObject(app)
                .frame(width: 660, height: 540)
        }

        .commands {
            AppCommands(app: app)
        }
    }
}
