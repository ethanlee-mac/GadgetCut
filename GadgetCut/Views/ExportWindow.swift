import AppKit
import SwiftUI

// MARK: - ExportWindow

/// The app-wide export window. Every export of every document window is
/// queued here, and the queue runs one job at a time so the local voice model
/// is never loaded twice.
struct ExportWindow: View {
    @EnvironmentObject private var app: AppState
    @State private var aspectChoice: AspectChoice = .current
    @State private var search: String = ""

    private enum AspectChoice: String, CaseIterable, Identifiable {
        case current
        case landscape
        case portrait
        case both

        var id: String { rawValue }

        var aspects: [Aspect] {
            switch self {
            case .current: return []
            case .landscape: return [.landscape]
            case .portrait: return [.portrait]
            case .both: return Aspect.allCases
            }
        }

        var localizationKey: String {
            switch self {
            case .current: return "batch.aspect.current"
            case .landscape: return "batch.aspect.169"
            case .portrait: return "batch.aspect.916"
            case .both: return "batch.aspect.both"
            }
        }
    }

    private var coordinator: ExportCoordinator { app.exportCoordinator }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            toolbar
            Divider().overlay(Theme.stroke)
            list
            Divider().overlay(Theme.stroke)
            footer
        }
        .frame(width: 720, height: 560)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.stack.3d.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.t("export.window.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(app.t("export.window.subtitle"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text2)
            }
            Spacer()
        }
        .padding(16)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: app.t("export.window.addProject"), systemName: "plus", kind: .standard) {
                addProjects()
            }
            SegmentedControl(
                items: AspectChoice.allCases,
                title: { app.t($0.localizationKey) },
                selection: $aspectChoice,
                compact: true
            )
            .frame(width: 260)
            Spacer()
            if coordinator.failedCount > 0 {
                AppButton(title: app.t("export.window.retry"), systemName: "arrow.clockwise", kind: .ghost) {
                    coordinator.retryFailed()
                }
            }
            if coordinator.doneCount > 0 {
                AppButton(title: app.t("export.window.clear"), systemName: "trash", kind: .ghost, compact: true) {
                    coordinator.clearFinished()
                }
            }
        }
        .padding(12)
    }

    // MARK: List

    @ViewBuilder
    private var list: some View {
        if coordinator.jobs.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "tray")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.text3)
                Text(app.t("export.window.empty"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(coordinator.jobs) { job in
                        row(job)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    private func row(_ job: ExportCoordinator.Job) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(job.state))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint(job.state))
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if job.state == .running {
                    ThinProgress(value: job.progress, height: 3)
                        .frame(maxWidth: 260)
                }
                if !detail(for: job).isEmpty {
                    Text(detail(for: job))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(job.state == .failed ? Theme.danger : Theme.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Badge(text: label(job.state), color: tint(job.state))
            if job.state == .running || job.state == .queued {
                AppButton(title: app.t("export.window.cancel"), kind: .ghost, compact: true) {
                    coordinator.cancel(job.id)
                }
            }
            if job.state == .done {
                AppButton(title: app.t("export.window.showFiles"), systemName: "folder", kind: .ghost, compact: true) {
                    NSWorkspace.shared.activateFileViewerSelecting(job.outputs)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    private func icon(_ state: ExportCoordinator.Job.State) -> String {
        switch state {
        case .queued: return "circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle"
        }
    }

    private func tint(_ state: ExportCoordinator.Job.State) -> Color {
        switch state {
        case .queued: return Theme.text3
        case .running: return Theme.accent
        case .done: return Theme.success
        case .failed: return Theme.danger
        case .cancelled: return Theme.warning
        }
    }

    private func label(_ state: ExportCoordinator.Job.State) -> String {
        switch state {
        case .queued: return app.t("batch.state.queued")
        case .running: return app.t("batch.state.running")
        case .done: return app.t("batch.state.done")
        case .failed: return app.t("batch.state.failed")
        case .cancelled: return app.t("export.window.cancelled")
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(app.t("export.window.summary")
                    .replacingOccurrences(of: "{n}", with: "\(coordinator.jobs.count)")
                    .replacingOccurrences(of: "{d}", with: "\(coordinator.doneCount)")
                    .replacingOccurrences(of: "{f}", with: "\(coordinator.failedCount)"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.text3)
                Spacer()
                if let folder = coordinator.jobs
                    .first(where: { $0.state == .done })?
                    .outputs.first?
                    .deletingLastPathComponent() {
                    AppButton(title: app.t("batch.openFolder"), systemName: "folder", kind: .ghost) {
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                    }
                }
            }
            // The queue is app-wide: closing this window must not look like
            // cancelling the export.
            Text(app.t("export.window.backgroundHint"))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
    }

    /// One line that explains where the job stands.
    private func detail(for job: ExportCoordinator.Job) -> String {
        if let error = job.error, !error.isEmpty { return error }
        switch job.state {
        case .running:
            return String(format: "%.0f%% · %@", job.progress * 100, app.t(job.message))
        case .done:
            return app.t("export.window.files")
                .replacingOccurrences(of: "{n}", with: "\(job.outputs.count)")
                .replacingOccurrences(of: "{s}", with: String(format: "%.1f", job.totalDuration))
        case .cancelled:
            return app.t("export.window.cancelled")
        default:
            return ""
        }
    }

    // MARK: Actions

    private func addProjects() {
        let panel = NSOpenPanel()
        panel.title = app.t("export.window.addProject")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = app.library.root
        panel.message = app.t("batch.addHint")
        guard panel.runModal() == .OK else { return }
        // `.current` means "render each package in its own saved ratio".
        let aspects = aspectChoice.aspects.isEmpty ? nil : aspectChoice.aspects
        coordinator.enqueue(
            packages: panel.urls,
            aspects: aspects,
            settings: app.settingsStore.settings,
            language: app.settingsStore.language
        )
    }
}


