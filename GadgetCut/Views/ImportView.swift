import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ImportView

struct ImportView: View {
    @EnvironmentObject private var model: AppModel
    /// Regenerating would throw away every compose edit, so the CTA asks first
    /// once a script already exists.
    @State private var confirmRegenerate = false
    /// When the confirmation is for a queued gadgetcut_plan, this holds its URL so
    /// the destructive action imports the plan instead of the Pick source.
    @State private var confirmGadgetcutPlanURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sourcePanel
                center
                checkPanel
            }
            if case .ready = model.importPhase, let product = model.importProduct {
                sourceJSONFooter(product: product)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .confirmationDialog(
            model.t("import.confirm.regenerate.title"),
            isPresented: $confirmRegenerate,
            titleVisibility: .visible
        ) {
            Button(model.t("import.confirm.regenerate.action"), role: .destructive) {
                if let planURL = confirmGadgetcutPlanURL {
                    confirmGadgetcutPlanURL = nil
                    Task { await model.importShortsPlanAsync(from: planURL) }
                } else {
                    Task { await model.startFromImport() }
                }
            }
            Button(model.t("import.confirm.keep")) {
                confirmGadgetcutPlanURL = nil
                model.keepEditsAndOpenCompose()
            }
            Button(model.t("common.cancel"), role: .cancel) {
                confirmGadgetcutPlanURL = nil
            }
        } message: {
            Text(model.t("import.confirm.regenerate.message"))
        }
    }

    /// The queued plan waits for an explicit click. If the current project
    /// already has a script, ask before replacing it, same as regeneration.
    private func requestGadgetcutPlanImport(_ url: URL) {
        if model.hasExistingScript {
            confirmGadgetcutPlanURL = url
            confirmRegenerate = true
        } else {
            Task { await model.importShortsPlanAsync(from: url) }
        }
    }

    // MARK: Source panel

    private var sourcePanel: some View {
        Panel(width: Metrics.leftPanel) {
            PanelHeader(title: model.t("import.source.title"), subtitle: model.t("import.source.subtitle")) {
                IconButton(systemName: "plus", help: model.t("import.button.open")) {
                    model.openJSONPanel()
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let name = model.sourceName {
                        sourceCard(name: name)
                        if let url = model.importProduct?.source.productLink {
                            HStack(spacing: 4) {
                                Image(systemName: "link").font(.system(size: 9)).foregroundStyle(Theme.text3)
                                Text(url.replacingOccurrences(of: "https://", with: ""))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Theme.text3)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                IconButton(systemName: "doc.on.doc", help: model.t("common.copy"), size: 9) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(url, forType: .string)
                                }
                            }
                        }
                        PanelDivider().padding(.vertical, 2)
                        SectionLabel(text: model.t("import.options.title"))
                        optionRow(model.t("import.option.download.title"), hint: model.t("import.option.download.hint"),
                                  isOn: binding(\.autoDownloadMedia))
                        optionRow(model.t("import.option.video.title"), hint: model.t("import.option.video.hint"),
                                  isOn: binding(\.includeProductVideo))
                        optionRow(model.t("import.option.skip.title"), hint: model.t("import.option.skip.hint"),
                                  isOn: binding(\.skipLowResolution))
                    } else {
                        SectionLabel(text: model.t("import.source.empty.title"))
                        Hint(text: model.t("import.empty.pasteHint"))
                        Hint(text: model.t("import.empty.hint"))
                    }
                }
                .padding(14)
            }
            PanelDivider()
            VStack(spacing: 6) {
                AppButton(title: model.t("import.button.open"), systemName: "square.and.arrow.down",
                          kind: .standard, wide: true) {
                    model.openJSONPanel()
                }
                AppButton(title: model.t("import.button.url"), systemName: "link",
                          kind: .standard, wide: true) {
                    model.showURLImport = true
                }
                .help(model.t("import.url.help"))
                AppButton(title: model.t("import.button.roundup"), systemName: "square.stack.3d.up",
                          kind: .ghost, compact: true, wide: true) {
                    model.openRoundupPanel()
                }
                .help(model.t("import.roundup.help"))
                AppButton(title: model.t("import.gadgetcut_plan.selectFile"), systemName: "doc.text.magnifyingglass",
                          kind: .ghost, compact: true, wide: true) {
                    model.openGadgetcutPlanPanel()
                }
                .help(model.t("import.gadgetcut_plan.selectFile.help"))
                VStack(alignment: .leading, spacing: 3) {
                    Hint(text: model.t("import.gadgetcut_plan.roleHint"), size: 8.5)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Image(systemName: model.hasSourcePick ? "link" : "link.badge.plus")
                            .font(.system(size: 8))
                            .foregroundStyle(model.hasSourcePick ? Theme.success : Theme.text3)
                        Text(model.t(model.hasSourcePick ? "import.gadgetcut_plan.pickStatus.linked" : "import.gadgetcut_plan.pickStatus.none"))
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AppButton(title: model.t("import.button.sample"), systemName: "sparkles",
                          kind: .ghost, compact: true, wide: true) {
                    model.openSampleJSON()
                }
                .help(model.t("import.sample.help"))
            }
            .padding(10)
        }
    }

    private func sourceCard(name: String) -> some View {
        HStack(spacing: 9) {
            Text("JSON")
                .font(.system(size: 7, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.cyan)
                .frame(width: 30, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(LinearGradient(colors: [Color(hex: 0x2A2A3A), Color(hex: 0x1E1E29)],
                                             startPoint: .top, endPoint: .bottom))
                )
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.strokeStrong, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(model.t("import.source.readonly"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
            }
            Spacer(minLength: 0)
            if let report = model.report, report.blockingCount > 0 {
                Badge(text: "ERR", color: Theme.danger)
            } else if model.project?.planSchema == ShortsPlanImportService.schemaValue {
                Badge(text: "plan", color: Theme.cyan)
            } else {
                Badge(text: "v2", color: Theme.success)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(model.report?.blockingCount ?? 0 > 0 ? Theme.danger.opacity(0.3) : Theme.stroke, lineWidth: 1))
    }

    private func optionRow(_ title: String, hint: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 10.5)).foregroundStyle(Theme.text2)
                Text(hint).font(.system(size: 9)).foregroundStyle(Theme.text3)
            }
            Spacer()
            Toggle("", isOn: isOn).toggleStyle(AppToggleStyle()).labelsHidden()
        }
        .frame(height: 28)
    }

    private func binding(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.settingsStore.settings[keyPath: keyPath] },
            set: { model.settingsStore.settings[keyPath: keyPath] = $0 }
        )
    }

    // MARK: Center

    private var center: some View {
        VStack(spacing: 0) {
            if let planURL = model.pendingGadgetcutPlanURL {
                gadgetcutPlanQueueCard(planURL)
            }
            switch model.importPhase {
            case .empty:
                emptyCenter
            case .loading(let progress, let message):
                gadgetcutStatusStrip(planKey: "import.gadgetcut_plan.status.importing", color: Theme.cyan)
                // `importProgress` blends measured download counters into the
                // phase's coarse placeholder, so the bar tracks real work.
                loadingCenter(progress: model.mediaLibrary.downloadStats == nil ? progress : model.importProgress, message: message)
            case .failed(let error):
                gadgetcutStatusStrip(
                    planKey: "import.gadgetcut_plan.status.failed",
                    color: Theme.danger,
                    force: error.code.hasPrefix("E-IMP-PLAN")
                )
                errorCenter(error)
            case .ready:
                if model.project?.planSchema == ShortsPlanImportService.schemaValue {
                    gadgetcutStatusStrip(planKey: "import.gadgetcut_plan.status.done", color: Theme.success, force: true)
                }
                if let product = model.importProduct {
                    productCenter(product)
                } else {
                    emptyCenter
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: [.fileURL, .json], isTargeted: nil) { providers in
            handleDrop(providers)
        }
    }

    /// Compact status row for the gadgetcut_plan import (queued → importing → done/failed).
    /// Normal Pick imports (`force == false`, no plan URL) stay clean.
    private func gadgetcutStatusStrip(planKey: String, color: Color, force: Bool = false) -> some View {
        Group {
            if force || model.pendingGadgetcutPlanURL != nil || model.sourcePlanURL != nil {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 6, height: 6)
                    Text(model.t(planKey))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(color)
                    if let planURL = model.sourcePlanURL ?? model.pendingGadgetcutPlanURL {
                        Text(planURL.lastPathComponent)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.2), lineWidth: 1))
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
        }
    }

    /// A detected or manually chosen gadgetcut_plan `shorts_plan.json` waits here until
    /// the explicit import click; nothing is applied while it is queued.
    private func gadgetcutPlanQueueCard(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.cyan)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.t("import.gadgetcut_plan.detected.title"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(url.lastPathComponent)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Badge(text: "PLAN", color: Theme.cyan)
            }
            Text(model.t("import.gadgetcut_plan.detected.subtitle"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
            if model.pendingGadgetcutReviewAvailable {
                HStack(spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { model.attachGadgetcutReview },
                        set: { model.setGadgetcutReviewAttached($0) }
                    ))
                    .toggleStyle(AppToggleStyle())
                    .labelsHidden()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.t("import.gadgetcut_plan.review.attach"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.text2)
                        if let reviewName = model.pendingGadgetcutReviewName {
                            Text(reviewName)
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.text3)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            AppButton(title: model.t("import.gadgetcut_plan.importAction"), systemName: "square.and.arrow.down", kind: .primary, compact: true) {
                requestGadgetcutPlanImport(url)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cyan.opacity(0.3), lineWidth: 1))
        .padding(.horizontal, 18)
        .padding(.top, 14)
    }

    private var emptyCenter: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 9) {
                Image(systemName: "doc.badge.arrow.up")
                    .font(.system(size: 21))
                    .foregroundStyle(Theme.text2)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
                Text(model.t("import.empty.title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t("import.empty.message"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
                HStack(spacing: 8) {
                    AppButton(title: model.t("import.button.open"), systemName: "square.and.arrow.down", kind: .primary) {
                        model.openJSONPanel()
                    }
                    AppButton(title: model.t("import.button.roundup"), systemName: "square.stack.3d.up") {
                        model.openRoundupPanel()
                    }
                    AppButton(title: model.t("import.button.paste"), systemName: "doc.on.clipboard") {
                        model.importClipboard()
                    }
                }
                .padding(.top, 2)
                Hint(text: model.t("import.roundup.help"), size: 9)
                Text(model.t("import.gadgetcut_plan.status.line")
                    .replacingOccurrences(of: "{plan}", with: model.t(model.pendingGadgetcutPlanURL != nil ? "import.gadgetcut_plan.status.planQueued" : "import.gadgetcut_plan.status.noPlan"))
                    .replacingOccurrences(of: "{pick}", with: model.t(model.hasSourcePick ? "import.gadgetcut_plan.status.pickLinked" : "import.gadgetcut_plan.status.noPick")))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                    .multilineTextAlignment(.center)
            }
            .padding(28)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        RadialGradient(colors: [Theme.accent.opacity(0.08), .clear],
                                       center: .top, startRadius: 0, endRadius: 240)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Theme.strokeStrong, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
            .frame(maxWidth: 460)
            Spacer()
            Hint(text: model.t("import.empty.supported"), size: 10)
                .multilineTextAlignment(.center)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadingCenter(progress: Double, message: String) -> some View {
        let thresholds: [Double] = [0.05, 0.10, 0.90, 0.92]
        return VStack(spacing: 14) {
            HStack(spacing: 10) {
                Spinner(size: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(message)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(model.t("import.loading.sub"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text3)
                }
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.text2)
            }
            ThinProgress(value: progress)
            VStack(alignment: .leading, spacing: 7) {
                loadingStep(model.t("import.loading.schema"), state: stepState(0, thresholds, progress))
                loadingStep(model.t("import.loading.product"), state: stepState(1, thresholds, progress))
                loadingStep(model.t("import.loading.media"), state: stepState(2, thresholds, progress))
                loadingStep(model.t("import.loading.probe"), state: stepState(3, thresholds, progress))
            }
            .padding(.top, 2)
            if let stats = model.mediaLibrary.downloadStats, stats.total > 0 {
                downloadPanel(stats)
            }
        }
        .padding(18)
        .frame(maxWidth: 560)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stepState(_ index: Int, _ thresholds: [Double], _ progress: Double) -> StepState {
        if progress >= thresholds[index] { return .done }
        let pending = thresholds.firstIndex { progress < $0 } ?? thresholds.count
        return index == pending ? .now : .waiting
    }

    // MARK: Download panel

    /// Real counters while media is coming down: per-kind counts, the current
    /// file, transferred bytes, speed and an ETA. Everything is measured, so
    /// the panel never shows invented percentages.
    private func downloadPanel(_ stats: MediaDownloadStats) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(model.t("import.download.title"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    Text("\(stats.finished)/\(stats.total)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                }
                if stats.plannedImages > 0 {
                    downloadRow(
                        title: model.t("import.download.images"),
                        systemName: "photo",
                        done: stats.finishedImages,
                        total: stats.plannedImages
                    )
                }
                if stats.plannedVideos > 0 {
                    downloadRow(
                        title: model.t("import.download.videos"),
                        systemName: "film",
                        done: stats.finishedVideos,
                        total: stats.plannedVideos
                    )
                }
                HStack(spacing: 10) {
                    if stats.bytesPerSecond > 0 {
                        Text("\(byteText(Int64(stats.bytesPerSecond)))/s")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                    if let eta = stats.etaSeconds(at: context.date) {
                        Text(model.t("import.download.eta")
                            .replacingOccurrences(of: "{time}", with: durationText(eta)))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                    }
                    Spacer()
                    if stats.failed > 0 {
                        Text(model.t("import.download.failed")
                            .replacingOccurrences(of: "{n}", with: "\(stats.failed)"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.danger)
                    }
                    if stats.reused > 0 {
                        Text(model.t("import.download.reused")
                            .replacingOccurrences(of: "{n}", with: "\(stats.reused)"))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                    }
                }
                if !stats.currentName.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(stats.currentName)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.text2)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if stats.currentExpected > 0 {
                                Text("\(byteText(stats.currentBytes)) / \(byteText(stats.currentExpected))")
                                    .font(.system(size: 8.5, design: .monospaced))
                                    .foregroundStyle(Theme.text3)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule()
                                    .fill(Theme.cyan.opacity(0.8))
                                    .frame(width: max(2, geo.size.width * stats.currentFraction))
                            }
                        }
                        .frame(height: 2)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.bg.opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))
        }
    }

    private func downloadRow(title: String, systemName: String, done: Int, total: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemName)
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
                .frame(width: 12)
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text2)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule()
                        .fill(done == total ? Theme.success.opacity(0.8) : Theme.accent.opacity(0.8))
                        .frame(width: max(2, geo.size.width * Double(done) / Double(max(total, 1))))
                }
            }
            .frame(height: 3)
            Text("\(done)/\(total)")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(done == total ? Theme.success : Theme.text3)
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteSizeText.string(bytes)
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, Int(seconds.rounded())))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    private enum StepState { case done, now, waiting }

    private func loadingStep(_ text: String, state: StepState) -> some View {
        HStack(spacing: 7) {
            Group {
                switch state {
                case .done: Image(systemName: "checkmark").foregroundStyle(Theme.success)
                case .now: Spinner(size: 10)
                case .waiting: Image(systemName: "clock").foregroundStyle(Theme.text3)
                }
            }
            .font(.system(size: 10))
            .frame(width: 12)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(state == .waiting ? Theme.text3 : (state == .now ? Theme.text : Theme.text2))
        }
    }

    private func errorCenter(_ error: AppError) -> some View {
        let detail = error.detail.isEmpty ? model.localizedError(error) : error.detail
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.danger)
                        .frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 11).fill(Theme.danger.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.t("import.error.title"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text(error.code)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xFF8A80))
                    }
                    Spacer()
                    Badge(text: "JSON", color: Theme.danger)
                }
                Text(model.localizedError(error))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text2)
                    .lineSpacing(2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("DETAIL")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                    Text(detail)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xFF9D95))
                        .textSelection(.enabled)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
                HStack(spacing: 8) {
                    AppButton(title: model.t("import.error.retry"), systemName: "arrow.clockwise", kind: .primary) {
                        if let planURL = model.pendingGadgetcutPlanURL {
                            requestGadgetcutPlanImport(planURL)
                        } else if model.project?.planSchema == ShortsPlanImportService.schemaValue {
                            model.reloadSource()
                        } else {
                            model.openJSONPanel()
                        }
                    }
                    AppButton(title: model.t("toolbar.debug"), systemName: "ladybug", kind: .ghost) {
                        model.showDebugPanel = true
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 540)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.danger.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func productCenter(_ product: Product) -> some View {
        VStack(spacing: 0) {
            if model.isRoundup {
                roundupStrip
            }
            productHeader(product)
            if product.lowResolutionCount > 0
                || product.media.contains(where: \.suspectedWrongProduct)
                || BrollPlanner.footage(in: product).isThin {
                warningStrip(product)
            }
            mediaSection(product)
        }
    }

    /// Rank chips for a Top N import. File name order is the ranking, so the
    /// chip number is the rank the script uses for hooks.
    private var roundupStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(model.importProducts.enumerated()), id: \.element.id) { index, product in
                    let selected = model.importProduct?.id == product.id
                    Button {
                        model.selectImportProduct(product.id)
                    } label: {
                        HStack(spacing: 7) {
                            Text("\(index + 1)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? Color.black.opacity(0.8) : Theme.text3)
                                .frame(width: 17, height: 17)
                                .background(Circle().fill(selected ? Theme.accent : Theme.elevated))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(NarrationText.shortTitle(product.source.resolvedTitle))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(selected ? Theme.text : Theme.text2)
                                    .lineLimit(1)
                                Text(product.source.resolvedPrice)
                                    .font(.system(size: 8.5, design: .monospaced))
                                    .foregroundStyle(Theme.warning)
                            }
                            if product.media.contains(where: { $0.status == .pending }) {
                                Spinner(size: 8)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.white.opacity(0.07) : Theme.elevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Theme.accent.opacity(0.55) : Theme.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(product.source.resolvedTitle)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
        .background(Color.black.opacity(0.12))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }

    private func productHeader(_ product: Product) -> some View {
        HStack(spacing: 12) {
            ZStack {
                if let primary = product.primaryImage, let image = model.mediaLibrary.image(for: primary) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Theme.elevated
                    Image(systemName: "photo").foregroundStyle(Theme.text3)
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.strokeStrong, lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let rank = model.importProductRank {
                        Badge(text: model.t("import.roundup.rank").replacingOccurrences(of: "{n}", with: "\(rank)"), color: Theme.accent)
                    }
                    Badge(text: product.source.resolvedMarketplace, color: Theme.text2)
                    Badge(text: "v2", color: Theme.success)
                    if let rating = product.source.rating, !rating.isEmpty {
                        Text("★ \(rating)").font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.warning)
                    }
                }
                Text(product.source.resolvedTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(product.source.resolvedPrice)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.warning)
                    Text("·").foregroundStyle(Theme.text3)
                    Text("\(product.media.count) \(model.t("import.media.items"))")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text3)
                    if let description = product.source.description, !description.isEmpty {
                        Text("·").foregroundStyle(Theme.text3)
                        Text(description)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 8)
            if let url = product.source.productLink, let link = URL(string: url) {
                AppButton(title: model.t("import.openSource"), systemName: "arrow.up.right", compact: true) {
                    NSWorkspace.shared.open(link)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func warningStrip(_ product: Product) -> some View {
        let skipLowRes = model.settingsStore.settings.skipLowResolution
        let footage = BrollPlanner.footage(in: product)
        return HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.warning)
            if product.lowResolutionCount > 0 {
                Text(model.t("import.warn.lowRes.title").replacingOccurrences(of: "{n}", with: "\(product.lowResolutionCount)"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xD9C76B))
                Text(model.t(skipLowRes ? "import.warn.lowRes.detail" : "import.warn.lowRes.kept"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
            }
            if product.media.contains(where: \.suspectedWrongProduct) {
                Text(model.t("import.warn.wrongProduct.short"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: 0xD9C76B))
            }
            if footage.isThin {
                Text(model.t(footage.isMissing ? "import.warn.video.none" : "import.warn.video.short")
                    .replacingOccurrences(of: "{s}", with: "\(Int(footage.totalSeconds.rounded()))"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.warning.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.warning.opacity(0.16), lineWidth: 1))
        .padding(.horizontal, 18)
    }

    @State private var mediaFilter: MediaFilter = .all
    /// Card tap opens the full-size preview; the check badge keeps toggling use.
    @State private var previewTarget: MediaPreviewTarget?
    /// Highlight follows the pointer while files or a picture hover the grid.
    @State private var isMediaDropTarget = false

    private enum MediaFilter: String, CaseIterable {
        case all, images, videos
        var key: String { "import.media.\(rawValue)" }
    }

    private func mediaSection(_ product: Product) -> some View {
        let filtered = product.media.filter { asset in
            switch mediaFilter {
            case .all: return true
            case .images: return asset.kind == .image
            case .videos: return asset.kind == .video
            }
        }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                SectionLabel(text: model.t("import.media.title"))
                Badge(text: "\(filtered.count)", color: Theme.text2)
                SegmentedControl(
                    items: MediaFilter.allCases,
                    title: { model.t($0.key) },
                    selection: $mediaFilter,
                    compact: true
                )
                .frame(width: 150)
                Spacer()
                if let stats = model.mediaLibrary.downloadStats, stats.total > 0 {
                    HStack(spacing: 4) {
                        Spinner(size: 9)
                        Text("\(model.t("import.media.downloading")) · \(stats.finished)/\(stats.total)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                } else if product.media.contains(where: { $0.status == .pending }) {
                    HStack(spacing: 4) {
                        Spinner(size: 9)
                        Text(model.t("import.media.downloading"))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                    }
                }
                AppButton(title: model.t("import.media.selectAll"), kind: .ghost, compact: true) {
                    model.selectAllMedia()
                }
                AppButton(title: model.t("import.media.add"), systemName: "plus", kind: .ghost, compact: true) {
                    model.pickMediaFiles(for: product.id)
                }
                .help(model.t("import.media.addHelp"))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
            .padding(.top, 2)

            ScrollView {
                if filtered.isEmpty {
                    mediaEmptyState
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(filtered) { asset in
                            mediaCard(asset)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
                }
            }
        }
        .onDrop(
            of: [UTType.fileURL, UTType.url, UTType.image],
            isTargeted: $isMediaDropTarget
        ) { providers in
            receiveMediaDrop(providers, product: product)
            return true
        }
        .overlay {
            if isMediaDropTarget {
                mediaDropOverlay
            }
        }
        .sheet(item: $previewTarget) { target in
            MediaPreviewSheet(model: model, assetID: target.id)
        }
    }

    /// Keeps the drop area visible before anything has been added, so the grid
    /// does not collapse to nothing on a product with an empty gallery.
    private var mediaEmptyState: some View {
        VStack(spacing: 5) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 20))
                .foregroundStyle(Theme.text3)
            Text(model.t("import.media.empty"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.text2)
            Text(model.t("import.media.emptyHint"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 104)
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }

    /// The listing body often has a better shot than the gallery. Dropping it
    /// here adds it to this product instead of leaving the user with no way in.
    private var mediaDropOverlay: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Theme.cyan.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.cyan.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
            .overlay(alignment: .center) {
                VStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 22))
                    Text(model.t("import.media.drop"))
                        .font(.system(size: 12, weight: .semibold))
                    Text(model.t("import.media.dropHint"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                }
                .foregroundStyle(Theme.text)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .allowsHitTesting(false)
    }

    /// Files win over links and links over bitmaps: a Finder drop is the exact
    /// file, a page drop of an image address gives the full-resolution
    /// original, and a bitmap is the fallback when the site offers nothing else.
    private func receiveMediaDrop(_ providers: [NSItemProvider], product: Product) {
        Task {
            var additions: [MediaAddition] = []
            for provider in providers {
                if let url = await droppedURL(provider, type: .fileURL), url.isFileURL {
                    additions.append(.file(url))
                } else if let url = await droppedURL(provider, type: .url),
                          let scheme = url.scheme?.lowercased(),
                          scheme == "http" || scheme == "https" {
                    additions.append(.remote(url))
                } else if let data = await droppedImageData(provider) {
                    additions.append(.image(data))
                }
            }
            guard !additions.isEmpty else { return }
            model.addMedia(additions, to: product.id)
        }
    }

    private func droppedURL(_ provider: NSItemProvider, type: UTType) async -> URL? {
        guard provider.hasItemConformingToTypeIdentifier(type.identifier) else { return nil }
        guard let item = try? await provider.loadItem(forTypeIdentifier: type.identifier, options: nil) else { return nil }
        if let url = item as? URL { return url }
        if let url = item as? NSURL { return url as URL }
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        if let text = item as? String { return URL(string: text) }
        return nil
    }

    private func droppedImageData(_ provider: NSItemProvider) async -> Data? {
        guard provider.canLoadObject(ofClass: NSImage.self) else { return nil }
        let image: NSImage? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                continuation.resume(returning: object as? NSImage)
            }
        }
        guard let image,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return png
    }

    private func mediaCard(_ asset: MediaAsset) -> some View {
        let selected = asset.isSelected
        let isWrong = asset.suspectedWrongProduct
        return Button {
            model.selectedMediaID = asset.id
            previewTarget = MediaPreviewTarget(id: asset.id)
        } label: {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Group {
                        if asset.kind == .video, let image = model.mediaLibrary.videoThumbnail(for: asset) {
                            Image(nsImage: image).resizable().scaledToFill()
                        } else if let image = model.mediaLibrary.image(for: asset) {
                            Image(nsImage: image).resizable().scaledToFill()
                        } else {
                            Theme.bg
                            Image(systemName: asset.kind == .video ? "film" : "photo")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.text3)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .aspectRatio(16 / 10, contentMode: .fill)
                    .clipped()
                    .opacity(isWrong ? 0.55 : 1)

                    if asset.status == .downloading {
                        let value = model.mediaLibrary.progress[asset.id] ?? 0
                        ZStack {
                            Color.black.opacity(0.55)
                            VStack(spacing: 5) {
                                Text("\(Int(value * 100))%")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                                ThinProgress(value: value, color: Theme.cyan, height: 2.5)
                                    .frame(width: 46)
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        if asset.status == .failed {
                            Badge(text: model.t("import.media.failedShort"), color: Theme.danger)
                        } else if asset.kind == .video {
                            Badge(text: "MP4", color: Theme.cyan, filled: false)
                        } else if isWrong {
                            Badge(text: model.t("import.media.wrongShort"), color: Theme.danger)
                        } else if asset.isLowResolution {
                            Badge(text: "LOW", color: Theme.warning)
                        }
                    }
                    .padding(5)

                    VStack {
                        Spacer()
                        HStack {
                            if asset.kind == .video {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .frame(maxWidth: .infinity)
                            }
                            Spacer()
                            if asset.pixelWidth > 0 {
                                Text(asset.kind == .video ? asset.durationText : "\(asset.pixelWidth)²")
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Theme.text2)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.55)))
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 4) {
                    Text(asset.displayName)
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.text2)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(asset.dimensionsText)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(asset.isLowResolution ? Theme.warning : (isWrong ? Color(hex: 0xFF8A80) : Theme.text3))
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 3)
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(selected ? Theme.accent.opacity(0.07) : Theme.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(isWrong ? Theme.danger.opacity(0.35) : (selected ? Theme.accent.opacity(0.5) : Theme.stroke), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .overlay {
            // A failed download is actionable: the tile says what happened and
            // retries just this file over the same measured download path.
            if asset.status == .failed, asset.remoteURL != nil {
                VStack(spacing: 5) {
                    Text(model.t("import.media.failedLong"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    AppButton(title: model.t("import.media.retry"), systemName: "arrow.clockwise", compact: true) {
                        model.retryMedia(asset.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.62)))
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                model.toggleMedia(asset.id)
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? Theme.accent : Color.white.opacity(0.55))
                    .background(Circle().fill(Color.black.opacity(0.45)).padding(1))
            }
            .buttonStyle(.plain)
            .padding(5)
            .help(model.t(selected ? "import.media.unuse" : "import.media.use"))
        }
        .help(asset.displayName)
    }

    // MARK: Right checks panel

    private var checkPanel: some View {
        Panel(width: Metrics.rightPanel) {
            PanelHeader(
                title: model.t("import.check.panelTitle"),
                subtitle: reportSubtitle
            ) {
                IconButton(systemName: "arrow.clockwise", help: model.t("import.error.retry")) {
                    model.reloadSource()
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let project = model.project, project.planSchema == ShortsPlanImportService.schemaValue {
                        planSummaryCard(project)
                    }
                    if let report = model.report {
                        scoreCard(report)
                        VStack(spacing: 0) {
                            ForEach(report.checks) { check in
                                checkRow(check)
                            }
                        }
                        priceCard
                    } else {
                        supportedFormats
                    }
                }
                .padding(14)
            }
            PanelDivider()
            VStack(spacing: 6) {
                Text(model.t("import.footer.note"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AppButton(title: model.t(model.hasExistingScript ? "import.button.regenerate" : "import.button.generate"),
                          systemName: "sparkles",
                          kind: .primary, wide: true, keyboard: "⌘R",
                          disabled: !model.canContinue || model.step == .importStep && model.product == nil) {
                    if model.hasExistingScript {
                        confirmRegenerate = true
                    } else {
                        Task { await model.startFromImport() }
                    }
                }
                .disabled(!model.canContinue)
                if model.canRestartFromSource {
                    AppButton(title: model.t("menu.restartSource"), systemName: "arrow.counterclockwise", kind: .ghost, compact: true, wide: true) {
                        model.requestRestartFromSource()
                    }
                }
                AppButton(title: model.t("import.button.again"), kind: .ghost, compact: true, wide: true) {
                    model.openJSONPanel()
                }
            }
            .padding(10)
        }
    }

    private var reportSubtitle: String {
        guard let report = model.report else { return model.t("import.check.emptySub") }
        return model.t("import.check.sub")
            .replacingOccurrences(of: "{b}", with: "\(report.blockingCount)")
            .replacingOccurrences(of: "{w}", with: "\(report.warningCount)")
    }

    private func planSummaryCard(_ project: Project) -> some View {
        let sceneCount = project.scenes.count
        let layoutCount = project.scenes.filter { $0.layout != nil }.count
        let mediaCount = project.scenes.filter { $0.mediaID != nil }.count
        let keywordCount = project.scenes.filter { !($0.keyword ?? "").isEmpty }.count
        let subtitleCount = project.scenes.filter { !($0.subtitle ?? "").isEmpty }.count
        let mediaHintCount = project.scenes.filter { !($0.planMediaHint ?? "").isEmpty }.count
        let reviewAttached = project.planReviewText != nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SectionLabel(text: model.t("import.gadgetcut_plan.summary.title"), color: Theme.cyan)
                Spacer()
                Badge(text: "plan v1", color: Theme.cyan)
            }
            Text(model.t("import.gadgetcut_plan.summary.scenes")
                .replacingOccurrences(of: "{n}", with: "\(sceneCount)"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.text2)
            Text(model.t("import.gadgetcut_plan.summary.layouts")
                .replacingOccurrences(of: "{n}", with: "\(layoutCount)"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
            Text(model.t("import.gadgetcut_plan.summary.media")
                .replacingOccurrences(of: "{n}", with: "\(mediaCount)"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
            Text(model.t("import.gadgetcut_plan.summary.fields")
                .replacingOccurrences(of: "{kw}", with: "\(keywordCount)/\(sceneCount)")
                .replacingOccurrences(of: "{sub}", with: "\(subtitleCount)/\(sceneCount)")
                .replacingOccurrences(of: "{layout}", with: "\(layoutCount)/\(sceneCount)")
                .replacingOccurrences(of: "{media}", with: "\(mediaHintCount)/\(sceneCount)"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .help(model.t("import.gadgetcut_plan.summary.fields.learnMore"))
            HStack(spacing: 4) {
                Image(systemName: reviewAttached ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 9))
                    .foregroundStyle(reviewAttached ? Theme.success : Theme.text3)
                Text(model.t(reviewAttached ? "import.gadgetcut_plan.summary.review.attached" : "import.gadgetcut_plan.summary.review.none"))
                    .font(.system(size: 9))
                    .foregroundStyle(reviewAttached ? Theme.text2 : Theme.text3)
            }
            if !model.hasSourcePick {
                Text(model.t("import.gadgetcut_plan.noPickRef.message"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                AppButton(title: model.t("import.gadgetcut_plan.linkPick"), systemName: "link",
                          kind: .standard, compact: true) {
                    model.openPickLinkPanel()
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.cyan.opacity(0.3), lineWidth: 1))
    }

    private func scoreCard(_ report: ImportReport) -> some View {
        HStack(spacing: 10) {
            ScoreRing(score: report.score)
            VStack(alignment: .leading, spacing: 2) {
                Text(report.blockingCount == 0 ? model.t("import.ready") : model.t("import.failed"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(report.blockingCount == 0 ? model.t("import.ready.hint") : model.t("import.failed.hint"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.stroke, lineWidth: 1))
    }

    private func checkRow(_ check: ImportCheck) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: check.severity == .ok ? "checkmark.circle" : (check.severity == .warning ? "exclamationmark.triangle" : "xmark.circle"))
                .font(.system(size: 12))
                .foregroundStyle(check.severity == .ok ? Theme.success : (check.severity == .warning ? Theme.warning : Theme.danger))
                .frame(width: 14)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.t(check.titleKey))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text2)
                Text(check.detail)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.045)).frame(height: 1)
        }
    }

    private var priceCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.importProduct?.source.resolvedPrice ?? "—")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.warning)
                Text(model.t("import.price.krw"))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                SectionLabel(text: model.t("import.price.label"), color: Theme.text3)
                Text(model.t("import.price.scriptHint"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))
    }

    private var supportedFormats: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: model.t("import.support.title"))
            VStack(spacing: 0) {
                checkRow(ImportCheck(severity: .ok, titleKey: "import.check.schema", detail: "v, title, images[], videos[]"))
                checkRow(ImportCheck(severity: .ok, titleKey: "import.support.images", detail: "JPG · PNG · WEBP · AVIF"))
                checkRow(ImportCheck(severity: .ok, titleKey: "import.support.video", detail: "MP4 · H.264 / HEVC"))
                checkRow(ImportCheck(severity: .warning, titleKey: "import.support.hls", detail: model.t("import.support.hls.detail")))
            }
        }
    }

    // MARK: JSON footer

    private func sourceJSONFooter(product: Product) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                SectionLabel(text: model.t("import.json.title"))
                Badge(text: model.t("import.json.readonly"), color: Theme.text2)
                Badge(text: "v2", color: Theme.success)
                Spacer()
                Text(model.sourceName ?? "")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                AppButton(title: model.t("common.copy"), systemName: "doc.on.doc", kind: .ghost, compact: true) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.prettyJSON(product.source), forType: .string)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 30)
            ScrollView(.vertical) {
                Text(Self.prettyJSON(product.source))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .textSelection(.enabled)
            }
        }
        .frame(height: 96)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }

    // MARK: Helpers

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let sorted = urls.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            Task { @MainActor in
                if sorted.count > 1 {
                    await model.openRoundupAsync(urls: sorted)
                } else if let url = sorted.first {
                    await model.openJSONAsync(url)
                }
            }
        }
        return true
    }

    private static func prettyJSON(_ payload: PickPayload) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}
