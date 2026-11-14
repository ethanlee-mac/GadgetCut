import AppKit
import SwiftUI

// MARK: - BatchExportView

/// The batch export window: a queue of saved projects that are exported one
/// after another with the current export settings.
struct BatchExportView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var queue = BatchExportQueue()
    @State private var aspectChoice: BatchAspectChoice = .current

    private enum BatchAspectChoice: String, CaseIterable, Identifiable {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            toolbar
            Divider().overlay(Theme.stroke)
            content
            Divider().overlay(Theme.stroke)
            footer
        }
        .frame(width: 720, height: 520)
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
                Text(model.t("batch.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t("batch.subtitle"))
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
            AppButton(title: model.t("batch.add"), systemName: "plus", kind: .standard) {
                addProjects()
            }
            SegmentedControl(
                items: BatchAspectChoice.allCases,
                title: { model.t($0.localizationKey) },
                selection: $aspectChoice,
                compact: true
            )
            .frame(width: 260)
            Spacer()
            if queue.failedCount > 0 {
                AppButton(title: model.t("batch.retry"), systemName: "arrow.clockwise", kind: .ghost) {
                    run(retryFailedOnly: true)
                }
            }
            AppButton(
                title: queue.isRunning ? model.t("batch.running") : model.t("batch.run"),
                systemName: queue.isRunning ? "hourglass" : "play.fill",
                kind: .primary,
                disabled: queue.isRunning || queue.items.isEmpty
            ) {
                run(retryFailedOnly: false)
            }
        }
        .padding(12)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if queue.items.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "tray")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.text3)
                Text(model.t("batch.empty"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(queue.items) { item in
                        row(item)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    private func row(_ item: BatchExportQueue.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: stateIcon(item.state))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(stateColor(item.state))
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if item.state == .running {
                    ThinProgress(value: item.progress, height: 3)
                        .frame(maxWidth: 260)
                }
                if !item.message.isEmpty {
                    Text(item.message)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(item.state == .failed ? Theme.danger : Theme.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Badge(text: stateLabel(item.state), color: stateColor(item.state))
            if item.state == .done {
                AppButton(title: model.t("batch.reveal"), systemName: "folder", kind: .ghost, compact: true) {
                    NSWorkspace.shared.activateFileViewerSelecting(item.outputs.isEmpty ? [item.folder] : item.outputs)
                }
            }
            if item.state != .running {
                IconButton(systemName: "xmark", help: model.t("common.remove"), size: 9) {
                    queue.remove(item.id)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    private func stateIcon(_ state: BatchExportQueue.Item.State) -> String {
        switch state {
        case .queued: return "circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func stateColor(_ state: BatchExportQueue.Item.State) -> Color {
        switch state {
        case .queued: return Theme.text3
        case .running: return Theme.accent
        case .done: return Theme.success
        case .failed: return Theme.danger
        }
    }

    private func stateLabel(_ state: BatchExportQueue.Item.State) -> String {
        switch state {
        case .queued: return model.t("batch.state.queued")
        case .running: return model.t("batch.state.running")
        case .done: return model.t("batch.state.done")
        case .failed: return model.t("batch.state.failed")
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.t("batch.summary")
                .replacingOccurrences(of: "{n}", with: "\(queue.items.count)")
                .replacingOccurrences(of: "{d}", with: "\(queue.doneCount)")
                .replacingOccurrences(of: "{f}", with: "\(queue.failedCount)"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
            Spacer()
            if queue.isRunning {
                AppButton(title: model.t("batch.cancel"), kind: .ghost) {
                    queue.cancel()
                }
            } else if !queue.outputFolders.isEmpty {
                AppButton(title: model.t("batch.openFolder"), systemName: "folder", kind: .ghost) {
                    NSWorkspace.shared.activateFileViewerSelecting(queue.outputFolders)
                }
            }
            if queue.doneCount > 0 {
                AppButton(title: model.t("batch.clearDone"), kind: .ghost) {
                    queue.clearFinished()
                }
            }
        }
        .padding(14)
    }

    // MARK: Actions

    private func addProjects() {
        let panel = NSOpenPanel()
        panel.title = model.t("batch.add")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.message = model.t("batch.addHint")
        if panel.runModal() == .OK {
            queue.add(projects: panel.urls)
            model.logger.info("Batch", "queued \(panel.urls.count) projects")
        }
    }

    private func run(retryFailedOnly: Bool) {
        let aspects = aspectChoice.aspects.isEmpty
            ? [model.aspect]
            : aspectChoice.aspects
        queue.run(
            settings: model.settingsStore.settings,
            language: model.settingsStore.language,
            aspects: aspects,
            retryFailedOnly: retryFailedOnly
        )
    }
}
