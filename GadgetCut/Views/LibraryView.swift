import AppKit
import SwiftUI

// MARK: - LibraryView

/// The project library. Every project lives in one managed folder, one
/// `.gadgetcut` package each, so the list is the app's home screen.
struct LibraryView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var search: String = ""
    @State private var renameText: String = ""
    /// One alert slot for both the rename prompt and errors. Two `.alert`
    /// modifiers on the same view fight for the presentation, and the second
    /// one (the error) used to swallow the rename dialog.
    @State private var dialog: Dialog?
    /// Bumped when a package is saved or removed so the cards reload.
    @State private var revision = 0

    private enum Dialog: Identifiable {
        case rename(ProjectLibrary.Entry)
        case error(String)

        var id: String {
            switch self {
            case .rename(let entry): return "rename-\(entry.url.path)"
            case .error(let message): return "error-\(message)"
            }
        }
    }

    private var entries: [ProjectLibrary.Entry] {
        _ = revision
        let all = app.library.entries()
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.folderName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            toolbar
            Divider().overlay(Theme.stroke)
            if let job = app.activeExportJob {
                ExportActivityBanner(job: job)
                Divider().overlay(Theme.stroke)
            } else if let job = app.recentFinishedExport {
                ExportFinishedBanner(job: job)
                Divider().overlay(Theme.stroke)
            }
            content
        }
        .frame(width: 940, height: 620)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .alert(dialogTitle, isPresented: Binding(
            get: { dialog != nil },
            set: { if !$0 { dialog = nil } }
        )) {
            dialogActions
        } message: {
            Text(dialogMessage)
        }
        .onReceive(NotificationCenter.default.publisher(for: .projectLibraryChanged)) { _ in
            revision += 1
        }
    }

    // MARK: Dialog

    private var dialogTitle: String {
        switch dialog {
        case .rename: return app.t("library.rename")
        case .error: return app.t("library.error.title")
        case nil: return ""
        }
    }

    private var dialogMessage: String {
        switch dialog {
        case .rename: return app.t("library.rename.hint")
        case .error(let message): return message
        case nil: return ""
        }
    }

    @ViewBuilder
    private var dialogActions: some View {
        switch dialog {
        case .rename:
            TextField(app.t("library.renamePlaceholder"), text: $renameText)
            Button(app.t("common.cancel"), role: .cancel) { dialog = nil }
            Button(app.t("common.save")) { commitRename() }
        case .error:
            Button(app.t("common.cancel"), role: .cancel) { dialog = nil }
        case nil:
            EmptyView()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.stack")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.t("library.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(app.library.root.path)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
        }
        .padding(16)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text3)
                TextField(app.t("library.search"), text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
            .frame(width: 240)

            AppButton(title: app.t("library.newProject"), systemName: "plus", kind: .primary) {
                newProject()
            }
            AppButton(title: app.t("library.openFolder"), systemName: "folder", kind: .ghost, compact: true) {
                app.library.revealRoot()
            }
            exportQueueButton
            Spacer()
            Text("v\(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.text3)
            Text(app.t("library.count").replacingOccurrences(of: "{n}", with: "\(entries.count)"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
        }
        .padding(12)
    }

    /// Always-visible way into the export queue. The banner above only exists
    /// while a job is running, so this is the home screen's permanent door to
    /// progress and results.
    private var exportQueueButton: some View {
        Button {
            openWindow(id: "export")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 10, weight: .medium))
                Text(app.t("library.exportQueue"))
                    .font(.system(size: 10.5, weight: .medium))
                if app.activeExportCount > 0 {
                    Text("\(app.activeExportCount)")
                        .font(.system(size: 8.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.bg)
                        .padding(.horizontal, 5)
                        .frame(height: 14)
                        .background(Capsule().fill(Theme.cyan))
                }
            }
            .foregroundStyle(Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(app.t("library.exportQueueHelp"))
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if entries.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "square.stack.3d.up.slash")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.text3)
                Text(search.isEmpty ? app.t("library.empty") : app.t("library.noResults"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                AppButton(title: app.t("library.newProject"), systemName: "plus", kind: .primary) {
                    newProject()
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                    ForEach(entries) { entry in
                        card(entry)
                    }
                }
                .padding(14)
            }
        }
    }

    private func card(_ entry: ProjectLibrary.Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: entry.isReadable ? "film.stack" : "exclamationmark.triangle")
                    .font(.system(size: 14))
                    .foregroundStyle(entry.isReadable ? Theme.cyan : Theme.warning)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.elevated))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(entry.folderName)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(app.t("library.scenes").replacingOccurrences(of: "{n}", with: "\(entry.sceneCount)"))
                Text(String(format: "%.1fs", entry.duration))
                Spacer()
                Text(entry.updatedAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.system(size: 9))
            .foregroundStyle(Theme.text3)
            HStack(spacing: 6) {
                AppButton(title: app.t("library.open"), systemName: "arrow.up.forward.app", compact: true) {
                    open(entry)
                }
                Spacer()
                IconButton(systemName: "pencil", help: app.t("library.rename"), size: 9) {
                    beginRename(entry)
                }
                IconButton(systemName: "folder", help: app.t("library.reveal"), size: 9) {
                    app.library.reveal(entry)
                }
                IconButton(systemName: "trash", help: app.t("library.trash"), size: 9) {
                    trash(entry)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous).fill(Theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous)
                .stroke(entry.isReadable ? Theme.stroke : Theme.warning.opacity(0.3), lineWidth: 1)
        )
    }

    // MARK: Actions

    private func open(_ entry: ProjectLibrary.Entry) {
        if let session = app.session(forProject: entry.url) {
            session.window?.makeKeyAndOrderFront(nil)
            app.activate(session)
            dismissLibrary()
            return
        }
        openWindow(value: ProjectRef.open(entry.url))
        dismissLibrary()
    }

    /// Opens a blank document window and gets the library out of the way.
    private func newProject() {
        openWindow(value: ProjectRef.new(UUID()))
        dismissLibrary()
    }

    /// The library is the home screen, not a window that stays behind every
    /// project. Once a document window is up it closes itself; ⌘⇧L brings it
    /// back. Deferring one runloop keeps the newly opened window from being
    /// dismissed along with the library.
    private func dismissLibrary() {
        DispatchQueue.main.async {
            dismissWindow(id: "library")
        }
    }

    private func beginRename(_ entry: ProjectLibrary.Entry) {
        guard canChange(entry) else { return }
        renameText = entry.title
        dialog = .rename(entry)
    }

    private func commitRename() {
        guard case .rename(let entry) = dialog else { return }
        dialog = nil
        do {
            _ = try app.library.rename(entry, to: renameText)
            revision += 1
        } catch {
            dialog = .error(error.localizedDescription)
        }
    }

    private func trash(_ entry: ProjectLibrary.Entry) {
        guard canChange(entry) else { return }
        do {
            try app.library.trash(entry)
            revision += 1
        } catch {
            dialog = .error(error.localizedDescription)
        }
    }

    /// The package cannot move while a document has it open or an export is
    /// still reading its media.
    private func canChange(_ entry: ProjectLibrary.Entry) -> Bool {
        guard !app.isProjectOpen(entry.url), !app.isProjectExporting(entry.url) else {
            dialog = .error(app.t("library.openGuard"))
            return false
        }
        return true
    }
}

// MARK: - Export activity banner

/// Shown on the library screen while any export is queued or running. Closing
/// a document window used to hide the only progress display; this banner (plus
/// the Dock badge) keeps the queue visible from the home screen.
struct ExportActivityBanner: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openWindow) private var openWindow
    let job: ExportCoordinator.Job

    var body: some View {
        Button {
            openWindow(id: "export")
        } label: {
            HStack(spacing: 10) {
                Spinner(size: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(job.title)
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
                ThinProgress(value: job.progress, height: 3)
                    .frame(width: 120)
                Spacer(minLength: 4)
                Text(app.t("library.exportOpen"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.cyan)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.cyan)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.strokeStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .help(app.t("library.exportOpen"))
    }

    /// "Exporting · 42% · 2 more queued" style summary.
    private var title: String {
        var text = app.t(job.state == .queued ? "export.status.queued" : "export.status.running")
        if job.state == .running {
            text += " · \(Int((job.progress * 100).rounded()))%"
        }
        let extra = app.activeExportCount - 1
        if extra > 0 {
            text += " · " + app.t("library.exportMore")
                .replacingOccurrences(of: "{n}", with: "\(extra)")
        }
        return text
    }
}

// MARK: - Export finished banner

/// Shown for a short while after a job finishes. The progress banner used to
/// vanish the instant the queue went idle, which read as "did my export work?".
/// The full result list stays in the export window until it is cleared, and the
/// toolbar button above is always there to bring that window back.
struct ExportFinishedBanner: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openWindow) private var openWindow
    let job: ExportCoordinator.Job

    var body: some View {
        Button {
            openWindow(id: "export")
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(job.title)
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(app.t(job.state == .done ? "export.window.showFiles" : "library.exportOpen"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.cyan)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.cyan)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(tint.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .help(app.t("library.exportQueueHelp"))
    }

    private var icon: String {
        switch job.state {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "slash.circle"
        default: return "checkmark.circle"
        }
    }

    private var tint: Color {
        switch job.state {
        case .done: return Theme.success
        case .failed: return Theme.warning
        default: return Theme.text3
        }
    }

    private var title: String {
        switch job.state {
        case .done: return app.t("library.exportDone")
        case .failed: return app.t("library.exportFailed")
        case .cancelled: return app.t("library.exportCancelled")
        default: return app.t("library.exportOpen")
        }
    }
}
