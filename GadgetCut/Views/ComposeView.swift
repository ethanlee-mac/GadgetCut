import AppKit
import SwiftUI

// MARK: - ComposeView

struct ComposeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showPresets = true
    @State private var previewingSceneID: UUID?
    @State private var brollNotice: String?
    @State private var translationTarget: TranslationService.Target = .english
    @State private var voiceAudition = VoicePreviewPlayer()
    @State private var voiceAuditionTask: Task<Void, Never>?
    @State private var auditionToken = 0
    @State private var isPreparingAudition = false
    @State private var showApplyAspectConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sceneList
                center
                inspector
            }
            scriptFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .confirmationDialog(
            model.t("aspect.applyTitle").replacingOccurrences(of: "{r}", with: model.otherAspect.label),
            isPresented: $showApplyAspectConfirm,
            titleVisibility: .visible
        ) {
            Button(
                model.t("aspect.applyAction").replacingOccurrences(of: "{r}", with: model.otherAspect.label),
                role: .destructive
            ) {
                model.applyCurrentEditsToOtherAspect()
            }
            Button(model.t("common.cancel"), role: .cancel) {}
        } message: {
            Text(model.t("aspect.applyMessage").replacingOccurrences(of: "{r}", with: model.otherAspect.label))
        }
        .onAppear {
            // The title field is the first focusable control in this screen.
            // macOS would otherwise focus and select it on launch, so the next
            // keystroke would replace the video title.
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .onDisappear {
            cancelVoiceAudition()
        }
    }

    // MARK: Scene list

    private var sceneList: some View {
        Panel(width: Metrics.leftPanel) {
            PanelHeader(
                title: model.t("compose.scenes.title"),
                subtitle: sceneListSubtitle
            ) {
                IconButton(systemName: "plus", help: model.t("compose.scene.add")) {
                    model.addScene()
                }
                .disabled(model.product == nil)
            }

            if model.scenes.isEmpty {
                VStack {
                    EmptyState(
                        icon: "sparkles",
                        title: model.t("compose.scenes.empty.title"),
                        message: model.t("compose.scenes.empty.message"),
                        actionTitle: model.t("compose.generate"),
                        action: { Task { await model.generateScript(useAI: !model.settingsStore.apiKey.isEmpty) } }
                    )
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.scenes.enumerated()), id: \.element.id) { index, scene in
                                sceneRow(scene, index: index)
                                    .id(scene.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: model.selectedSceneID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
                PanelDivider()
                HStack {
                    AppButton(title: model.t("compose.scene.add"), systemName: "plus", kind: .ghost, compact: true) {
                        model.addScene()
                    }
                    Spacer()
                    Text(String(format: "%.1fs", model.timeline.totalDuration))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                }
                .padding(9)
            }
        }
    }

    private var sceneListSubtitle: String {
        guard !model.scenes.isEmpty else { return model.t("compose.scenes.subtitleEmpty") }
        return model.t("compose.scenes.subtitle")
            .replacingOccurrences(of: "{n}", with: "\(model.scenes.count)")
            .replacingOccurrences(of: "{t}", with: String(format: "%.1fs", model.timeline.totalDuration))
    }

    private func sceneRow(_ scene: Scene, index: Int) -> some View {
        let selected = model.selectedSceneID == scene.id
        return Button {
            model.selectScene(scene.id)
        } label: {
            HStack(spacing: 7) {
                Rectangle()
                    .fill(selected ? Theme.accent : .clear)
                    .frame(width: 2, height: 34)
                    .clipShape(Capsule())
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(selected ? Theme.text2 : Theme.text3)
                    .frame(width: 16)
                sceneThumb(scene)
                    .frame(width: 42, height: 27)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Badge(text: model.t(scene.kind.localizationKey), color: Color(hexString: scene.kind.badgeColorHex) ?? Theme.text2)
                        Text(String(format: "%.1fs", scene.duration))
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                    Text(scene.text)
                        .font(.system(size: 10))
                        .foregroundStyle(selected ? Theme.text : Theme.text2)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? Color.white.opacity(0.055) : .clear)
            )
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.t("compose.scene.duplicate")) { model.duplicateScene(scene.id) }
            Button(model.t("compose.scene.moveUp")) { model.moveScene(scene.id, offset: -1) }
            Button(model.t("compose.scene.moveDown")) { model.moveScene(scene.id, offset: 1) }
            Divider()
            Button(model.t("compose.scene.delete"), role: .destructive) { model.deleteScene(scene.id) }
        }
    }

    @ViewBuilder
    private func sceneThumb(_ scene: Scene) -> some View {
        if let asset = model.mediaAsset(for: scene),
           let image = asset.kind == .video ? model.mediaLibrary.videoThumbnail(for: asset) : model.mediaLibrary.image(for: asset) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            Theme.elevated
            Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(Theme.text3)
        }
    }

    // MARK: Center

    private var center: some View {
        Group {
            if model.scriptPhase == .generating {
                generationCenter
            } else if case .failed(let error) = model.scriptPhase {
                scriptErrorCenter(error)
            } else if let scene = model.selectedScene {
                sceneCenter(scene)
            } else if model.scenes.isEmpty {
                emptyCenter
            } else {
                EmptyState(icon: "rectangle.on.rectangle", title: model.t("compose.select.title"), message: model.t("compose.select.message"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [Color(hex: 0x0E0E14), Theme.bg], startPoint: .top, endPoint: .bottom)
        )
    }

    private var emptyCenter: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 8)
            Image(systemName: "sparkles")
                .font(.system(size: 19))
                .foregroundStyle(Theme.accent)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 11).fill(Theme.elevated))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.stroke, lineWidth: 1))
            Text(model.t("compose.empty.title"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(model.t("compose.empty.message"))
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.text3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 8) {
                ForEach(StylePreset.all) { preset in
                    presetCard(preset)
                }
            }
            .padding(.top, 2)
            AppButton(title: model.t("compose.generate"), systemName: "sparkles", kind: .primary, keyboard: "⌘R") {
                Task { await model.generateScript(useAI: !model.settingsStore.apiKey.isEmpty) }
            }
            .padding(.top, 2)
            Text(model.t("compose.empty.footnote"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
            Spacer()
        }
        .padding(20)
    }

    private func presetCard(_ preset: StylePreset) -> some View {
        let selected = model.project?.stylePresetID == preset.id
        return Button {
            model.setStylePreset(preset.id)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.bg)
                    Text(model.t(preset.sampleKey))
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(Theme.text)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .padding(4)
                }
                .frame(height: 34)
                Text(model.t(preset.nameKey))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t(preset.detailKey))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
            }
            .padding(8)
            .frame(width: 128)
            .background(RoundedRectangle(cornerRadius: 9).fill(selected ? Theme.accent.opacity(0.08) : Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Theme.accent.opacity(0.55) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var generationCenter: some View {
        let progress = model.scriptProgress
        return VStack(spacing: 11) {
            HStack(spacing: 10) {
                Spinner(size: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.t("compose.generating.title"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(progress?.productLabel ?? model.t("compose.generating.sub"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text(modelBadge(progress))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(1)
            }
            if let progress {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text(stageSummary(progress))
                            Spacer()
                            Text(timingText(progress, at: context.date))
                        }
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                        ThinProgress(value: progress.fraction(at: context.date))
                    }
                }
                stageChecklist(progress)
                summaryBeatsView(progress)
                Text(model.t(progress.hasMeasuredTiming
                             ? "compose.generating.eta.measured"
                             : "compose.generating.eta.first"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
            } else {
                ThinProgress(value: 0.05)
            }
            Text(model.t("compose.generating.note"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
        }
        .padding(16)
        .frame(maxWidth: 520)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func modelBadge(_ progress: ScriptProgress?) -> String {
        if let progress, !progress.usedAI {
            return model.t("compose.generating.local")
        }
        let name = progress?.modelName ?? model.settingsStore.settings.llmModel
        return name.isEmpty ? "—" : name
    }

    /// Text for the current real pipeline stage, not a decorative fixed step.
    private func stageSummary(_ progress: ScriptProgress) -> String {
        switch progress.stage {
        case .preparing:
            return model.t("compose.generating.stage.prepare")
        case .requesting(let attempt):
            return String(
                format: model.t(attempt > 1
                                ? "compose.generating.stage.request.retry"
                                : "compose.generating.stage.request.attempt"),
                attempt
            )
        case .reviewing:
            return model.t("compose.generating.stage.review")
        case .repairing(let issues):
            return String(format: model.t("compose.generating.stage.repair.active"), issues)
        case .building:
            return model.t("compose.generating.stage.build")
        case .finished(let count):
            return String(format: model.t("compose.generating.stage.finished"), count)
        }
    }

    private func timingText(_ progress: ScriptProgress, at now: Date) -> String {
        let elapsed = ScriptProgress.durationText(progress.elapsed(at: now))
        let remaining = progress.expectedSeconds - progress.elapsed(at: now)
        if remaining > 1 {
            return String(
                format: model.t("compose.generating.timing"),
                elapsed,
                ScriptProgress.durationText(remaining)
            )
        }
        return String(format: model.t("compose.generating.timing.over"), elapsed)
    }

    private func stageChecklist(_ progress: ScriptProgress) -> some View {
        let current = stageIndex(progress.stage)
        return VStack(alignment: .leading, spacing: 6) {
            genStep(model.t("compose.generating.stage.prepare"), state: stepState(0, current: current))
            genStep(requestStepText(progress), state: stepState(1, current: current))
            genStep(model.t("compose.generating.stage.review"), state: stepState(2, current: current))
            genStep(repairStepText(progress), state: repairState(progress, current: current))
            genStep(model.t("compose.generating.stage.build"), state: stepState(4, current: current))
        }
    }

    private static let repairStepIndex = 3

    /// The repair request only happens when the quality gate finds weak lines.
    /// Saying "done" when it never ran would be a lie, so a passed review shows
    /// it as skipped.
    private func repairState(_ progress: ScriptProgress, current: Int) -> GenStepState {
        if current == Self.repairStepIndex { return .now }
        if current > Self.repairStepIndex {
            return progress.didRepair ? .done : .skipped
        }
        return .waiting
    }

    private func repairStepText(_ progress: ScriptProgress) -> String {
        if case .repairing(let issues) = progress.stage {
            return String(format: model.t("compose.generating.stage.repair.active"), issues)
        }
        if stageIndex(progress.stage) > Self.repairStepIndex, !progress.didRepair {
            return model.t("compose.generating.stage.repair.skipped")
        }
        return model.t("compose.generating.stage.repair")
    }

    private func stageIndex(_ stage: ScriptProgress.Stage) -> Int {
        switch stage {
        case .preparing: return 0
        case .requesting: return 1
        case .reviewing: return 2
        case .repairing: return 3
        case .building: return 4
        case .finished: return 5
        }
    }

    private func stepState(_ index: Int, current: Int) -> GenStepState {
        if index < current { return .done }
        if index == current { return .now }
        return .waiting
    }

    private func requestStepText(_ progress: ScriptProgress) -> String {
        if case .requesting(let attempt) = progress.stage, attempt > 1 {
            return String(format: model.t("compose.generating.stage.request.retry"), attempt)
        }
        return model.t("compose.generating.stage.request")
    }

    private func summaryBeatsView(_ progress: ScriptProgress) -> some View {
        let shown = Array(progress.summaryBeats.prefix(4))
        let expectedScenes = progress.summaryBeats.count + 3
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(model.t("compose.generating.beats.title"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.text2)
                Spacer()
                if !progress.summaryBeats.isEmpty {
                    Text(String(format: model.t("compose.generating.beats.scenes"), expectedScenes))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                }
            }
            if shown.isEmpty {
                Text(model.t("compose.generating.beats.empty"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
            } else {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, beat in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.accent)
                        Text(beat)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.text2)
                            .lineLimit(1)
                    }
                }
                if progress.summaryBeats.count > shown.count {
                    Text(String(
                        format: model.t("compose.generating.beats.more"),
                        progress.summaryBeats.count - shown.count
                    ))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))
    }

    private enum GenStepState { case done, now, waiting, skipped }

    private func genStep(_ text: String, state: GenStepState) -> some View {
        HStack(spacing: 7) {
            Group {
                switch state {
                case .done: Image(systemName: "checkmark").foregroundStyle(Theme.success)
                case .now: Spinner(size: 10)
                case .waiting: Image(systemName: "clock").foregroundStyle(Theme.text3)
                case .skipped: Image(systemName: "minus").foregroundStyle(Theme.text3)
                }
            }
            .font(.system(size: 10))
            .frame(width: 12)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(state == .waiting || state == .skipped
                                 ? Theme.text3
                                 : (state == .now ? Theme.text : Theme.text2))
        }
    }

    private func scriptErrorCenter(_ error: AppError) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.danger)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Theme.danger.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.t("compose.error.title"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(error.code)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xFF8A80))
                }
                Spacer()
                Badge(text: model.t("compose.error.badge"), color: Theme.danger)
            }
            Text(model.localizedError(error))
                .font(.system(size: 11))
                .foregroundStyle(Theme.text2)
            if !error.detail.isEmpty {
                Text(error.detail)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Color(hex: 0xFF9D95))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.bg))
            }
            HStack(spacing: 8) {
                AppButton(title: model.t("compose.error.retry"), systemName: "arrow.clockwise", kind: .primary) {
                    Task { await model.generateScript(useAI: true) }
                }
                AppButton(title: model.t("compose.error.local"), systemName: "sparkles") {
                    Task { await model.useLocalDraft() }
                }
                AppButton(title: model.t("compose.error.manual"), kind: .ghost) {
                    model.addScene()
                }
            }
            Text(model.t("compose.error.keep"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
        }
        .padding(16)
        .frame(maxWidth: 540)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.danger.opacity(0.24), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sceneCenter(_ scene: Scene) -> some View {
        let index = model.selectedSceneIndex ?? 0
        let timed = model.timeline.scenes.first { $0.scene.id == scene.id }
        let localProgress: Double = {
            guard let timed else { return 0 }
            return min(max((model.playhead - timed.start) / max(timed.duration, 0.001), 0), 1)
        }()
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                SectionLabel(text: String(format: "SCENE %02d", index + 1), color: Theme.text2)
                Badge(text: model.t(scene.kind.localizationKey), color: Color(hexString: scene.kind.badgeColorHex) ?? Theme.text2)
                if let timed {
                    Text("\(TimelineBuilder.timecode(timed.start)) – \(TimelineBuilder.timecode(timed.end))")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                }
                Spacer()
                IconButton(systemName: "chevron.left", help: model.t("common.previous")) {
                    if index > 0 { model.selectScene(model.scenes[index - 1].id) }
                }
                .disabled(index == 0)
                Text(String(format: "%02d / %02d", index + 1, model.scenes.count))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                IconButton(systemName: "chevron.right", help: model.t("common.next")) {
                    if index < model.scenes.count - 1 { model.selectScene(model.scenes[index + 1].id) }
                }
                .disabled(index >= model.scenes.count - 1)
            }
            .padding(.horizontal, 16)
            .frame(height: 34)

            PreviewCanvas(
                project: model.project!,
                scene: scene,
                aspect: model.aspect,
                mediaLibrary: model.mediaLibrary,
                localProgress: localProgress,
                sceneIndex: index,
                sceneCount: model.scenes.count,
                showGuides: false,
                isSubtitleSelected: false,
                isEditable: false,
                isActive: !model.isExporting,
                channelName: model.settingsStore.settings.channelName
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
            .padding(.horizontal, 18)

            transport(for: scene)
                .padding(.horizontal, 18)
                .padding(.top, 4)

            titleBar
                .padding(.horizontal, 16)
                .padding(.top, 8)

            editorCard(scene)
                .padding(.horizontal, 16)
                .padding(.top, 8)

            translationBar(scene)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }

    /// Dubbing controls. The translated wording replaces the scene text, so the
    /// same sentence is spoken and captioned; the original stays one click away.
    private func translationBar(_ scene: Scene) -> some View {
        let isTranslating = model.translationPhase == .translating
        let translated = scene.originalText != nil
        return HStack(spacing: 8) {
            Image(systemName: "globe")
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
            Text(model.t("translate.title"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.text2)

            SegmentedControl(
                items: TranslationService.Target.allCases,
                title: { model.t($0.localizationKey) },
                selection: Binding(
                    get: { translationTarget },
                    set: { translationTarget = $0 }
                ),
                compact: true
            )
            .frame(width: 148)

            AppButton(
                title: isTranslating ? model.t("translate.working") : model.t("translate.run"),
                systemName: isTranslating ? "hourglass" : "character.bubble",
                compact: true,
                disabled: isTranslating || model.scenes.isEmpty
            ) {
                Task { await model.translateScenes(to: translationTarget) }
            }
            .help(model.t("translate.help"))

            if translated {
                Badge(text: model.t("translate.badge"), color: Theme.cyan)
                AppButton(title: model.t("translate.revertScene"), systemName: "arrow.uturn.backward", kind: .ghost, compact: true) {
                    model.revertSceneTranslation(scene.id)
                }
                .help(model.t("translate.revertScene.help"))
            }

            Spacer()

            if case .failed(let detail) = model.translationPhase {
                Text(detail)
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.danger)
                    .lineLimit(1)
            } else if translated {
                Text(model.t("translate.state"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    private func transport(for scene: Scene) -> some View {
        HStack(spacing: 8) {
            Button {
                model.togglePlayback()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(model.t("compose.transport.playAll"))

            if model.isPreparingVoicePreview {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                    .frame(width: 14, height: 14)
                    .help(model.t("compose.transport.voicePreparing"))
            }

            Button {
                model.playScene(scene.id)
            } label: {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(model.scenePreviewID == scene.id ? Theme.accent : Theme.text2)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(model.scenePreviewID == scene.id ? Theme.accent.opacity(0.14) : Color.white.opacity(0.05)))
            }
            .buttonStyle(.plain)
            .help(model.t("compose.transport.sceneOnly"))

            Text(TimelineBuilder.timecode(model.playhead))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text2)
                .frame(width: 44, alignment: .trailing)
            Slider(
                value: Binding(get: { model.playhead }, set: { model.seek(to: $0) }),
                in: 0...max(model.timeline.totalDuration, 0.01)
            )
            .controlSize(.mini)
            .tint(Theme.accent)
            Text(TimelineBuilder.timecode(model.timeline.totalDuration))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
            Badge(text: "540p", color: Theme.text2)
        }
        .frame(height: 26)
    }

    /// Project-level title: the video headline, intro card, export filename
    /// and YouTube description all use it. Scene rows below keep their own text.
    private var titleBar: some View {
        let title = model.project?.title ?? ""
        let overLimit = title.count > AppModel.maxTitleLength
        return HStack(spacing: 8) {
            Image(systemName: "textformat.size")
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
            Text(model.t("compose.title.label"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.text2)
                .frame(width: 52, alignment: .leading)
            TextField(model.t("compose.title.placeholder"), text: Binding(
                get: { model.project?.title ?? "" },
                set: { model.updateProjectTitle($0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.text)
            Text("\(title.count) / \(AppModel.maxTitleLength)")
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(overLimit ? Theme.warning : Theme.text3)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.bg.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
        .help(model.t("compose.title.help"))
    }

    private func editorCard(_ scene: Scene) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Badge(text: model.t(scene.kind.localizationKey), color: Color(hexString: scene.kind.badgeColorHex) ?? Theme.text2)
                Text(model.t("compose.scene.label").replacingOccurrences(of: "{n}", with: String(format: "%02d", (model.selectedSceneIndex ?? 0) + 1)))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(scene.text.count) / \(NarrationText.scriptLimit)")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                Spacer()
                AppButton(
                    title: previewingSceneID == scene.id ? model.t("compose.ttsPreviewing") : model.t("compose.ttsPreview"),
                    systemName: previewingSceneID == scene.id ? "hourglass" : "mic",
                    compact: true,
                    disabled: previewingSceneID != nil || scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    previewVoice(scene)
                }
                .help(model.t("compose.ttsPreview.help"))
                AppButton(
                    title: model.rewritingSceneID == scene.id ? model.t("compose.rewriting") : model.t("compose.regenerate"),
                    systemName: model.rewritingSceneID == scene.id ? "hourglass" : "sparkles",
                    compact: true,
                    disabled: model.rewritingSceneID != nil || scene.kind == .intro || scene.kind == .outro
                ) {
                    Task { await model.rewriteScene(scene.id) }
                }
                .help(model.t("compose.regenerate.help"))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)

            SceneTextEditor(
                text: Binding(
                    get: { scene.text },
                    set: { model.updateSceneText(scene.id, text: $0) }
                ),
                maxLength: NarrationText.scriptLimit
            )
            .padding(.horizontal, 7)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bg.opacity(0.55)))

            HStack(spacing: 6) {
                Text(model.t("compose.caption.label"))
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Theme.text3)
                Text("\(scene.captionText.count) / \(NarrationText.captionLimit)")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                Spacer()
                Text(model.t("compose.caption.hint"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.top, 5)

            SceneTextEditor(
                text: Binding(
                    get: { scene.captionText },
                    set: { model.updateSceneSubtitle(scene.id, subtitle: $0) }
                ),
                maxLength: NarrationText.captionLimit
            )
            .padding(.horizontal, 7)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bg.opacity(0.4)))

            HStack(spacing: 4) {
                Image(systemName: "return")
                    .font(.system(size: 8))
                Text(model.t("compose.lineBreak.hint"))
                    .font(.system(size: 8.5))
                Spacer()
            }
            .foregroundStyle(Theme.text3)
            .padding(.horizontal, 10)
            .padding(.top, 3)

            HStack(spacing: 6) {
                if let keyword = scene.keyword, !keyword.isEmpty {
                    Text(keyword)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                        .padding(.horizontal, 5)
                        .frame(height: 17)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.warning.opacity(0.10)))
                }
                Text(model.t("compose.keyword.hint"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                Spacer()
                Text(model.t(scene.motion.localizationKey))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                Text("·").foregroundStyle(Theme.text3)
                Text(String(format: "%.2fs", scene.duration))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.stroke, lineWidth: 1))
    }

    /// Pausing during a scene and pressing the inspector button turns the
    /// source frame currently on screen into the new start. The composed frame
    /// does not jump because the playhead stays where it was.
    private func usePlayheadAsTrimStart(_ scene: Scene) {
        guard let timed = model.timeline.scenes.first(where: { $0.scene.id == scene.id }) else { return }
        let local = min(max(model.playhead - timed.start, 0), scene.duration)
        let source = scene.mediaStartValue + local
        model.pause()
        model.updateSceneMediaStart(scene.id, start: source)
    }

    private func previewVoice(_ scene: Scene) {
        let text = scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, previewingSceneID == nil else { return }
        previewingSceneID = scene.id
        Task { @MainActor in
            let started = Date()
            do {
                let result = try await model.synthesizeVoicePreview(text: text)
                let wall = Date().timeIntervalSince(started)
                model.logger.info(
                    "Voice",
                    String(format: "compose preview %@ · %.1fs audio · %.1fs wall · fallback=%@",
                           result.engine.rawValue, result.duration, wall, result.usedFallback ? "yes" : "no")
                )
            } catch {
                model.banner = (error as? AppError)
                    ?? AppError(.audio, 99, messageKey: "error.audio.tts", detail: error.localizedDescription)
                model.logger.warn("Voice", "compose preview failed: \(error.localizedDescription)")
            }
            previewingSceneID = nil
        }
    }

    // MARK: Inspector

    private func mediaAsset(for scene: Scene) -> MediaAsset? {
        switch scene.kind {
        case .intro:
            return model.project?.intro
        case .outro:
            return model.project?.outro
        default:
            guard let id = scene.mediaID else { return nil }
            return model.project?.product?.media.first { $0.id == id }
        }
    }

    /// Last earlier scene that already uses this clip, so the trim panel can
    /// offer "continue from there" instead of replaying the same seconds.
    private func previousSceneUsingSameMedia(_ scene: Scene) -> Int? {
        guard let scenes = model.project?.scenes,
              let index = scenes.firstIndex(where: { $0.id == scene.id }),
              let mediaID = scene.mediaID else { return nil }
        return scenes[..<index].lastIndex(where: { $0.mediaID == mediaID })
    }

    /// Scene numbers that share this clip, shown on the picker tile. Nil when
    /// the clip is used once, which is the common case.
    private func sceneUsage(_ asset: MediaAsset) -> String? {
        let numbers = model.scenes.enumerated().compactMap { index, scene in
            scene.mediaID == asset.id ? index + 1 : nil
        }
        guard numbers.count > 1 else { return nil }
        return numbers.map(String.init).joined(separator: "·")
    }

    private var inspector: some View {
        Panel(width: Metrics.rightPanel) {
            PanelHeader(
                title: model.t("compose.inspector.title"),
                subtitle: inspectorSubtitle
            ) {
                EmptyView()
            }

            if let scene = model.selectedScene {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                SectionLabel(text: model.t("aspect.section"))
                                Spacer()
                                Badge(text: model.t("finish.inspector.aspectOnly")
                                    .replacingOccurrences(of: "{r}", with: model.aspect.label), color: Theme.cyan)
                            }
                            AppButton(
                                title: model.t("aspect.applyButton").replacingOccurrences(of: "{r}", with: model.otherAspect.label),
                                systemName: "doc.on.doc",
                                compact: true,
                                wide: true
                            ) {
                                showApplyAspectConfirm = true
                            }
                            Hint(text: model.t("aspect.applyHint").replacingOccurrences(of: "{r}", with: model.otherAspect.label), size: 9)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: model.t("compose.inspector.kind"))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                                ForEach([SceneKind.hook, .feature, .price, .cta]) { kind in
                                    Button {
                                        model.updateSceneKind(scene.id, kind: kind)
                                    } label: {
                                        Text(model.t(kind.localizationKey))
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(scene.kind == kind ? Theme.text : Theme.text3)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 25)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(scene.kind == kind ? Color.white.opacity(0.10) : Color.black.opacity(0.2)))
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: model.t("compose.inspector.layout"))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                                layoutChip(title: model.t("layout.none"), selected: scene.layout == nil) {
                                    model.updateSceneLayout(scene.id, layout: nil)
                                }
                                ForEach(SceneLayout.allCases) { layout in
                                    layoutChip(title: model.t(layout.localizationKey), selected: scene.layout == layout) {
                                        model.updateSceneLayout(scene.id, layout: layout)
                                    }
                                }
                            }
                            Hint(text: layoutHint(scene.layout), size: 9)
                        }

                        if let variants = model.project?.variants {
                            if scene.effectiveRole == .hook, variants.hooks.count > 1 {
                                variantSection(
                                    title: model.t("compose.inspector.variantHook"),
                                    values: variants.hooks,
                                    selected: variants.selectedHook
                                ) { index in
                                    model.selectVariant(hookIndex: index)
                                }
                            } else if scene.effectiveRole == .cta, variants.ctas.count > 1 {
                                variantSection(
                                    title: model.t("compose.inspector.variantCTA"),
                                    values: variants.ctas,
                                    selected: variants.selectedCTA
                                ) { index in
                                    model.selectVariant(ctaIndex: index)
                                }
                            }
                        }

                        mediaPicker(scene)

                        heroScaleControl(scene)

                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: model.t("compose.inspector.motion"))
                            if let asset = mediaAsset(for: scene), asset.kind == .video {
                                Hint(text: model.t("compose.inspector.motionVideo"), size: 9)
                            } else {
                                SegmentedControl(
                                    items: MotionKind.allCases,
                                    title: { model.t($0.localizationKey) },
                                    selection: Binding(get: { scene.motion }, set: { model.updateSceneMotion(scene.id, motion: $0) }),
                                    compact: true
                                )
                                Hint(text: motionHint(scene.motion), size: 9)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SectionLabel(text: model.t("compose.inspector.duration"))
                                Spacer()
                                Badge(text: model.t("compose.inspector.ttsMatched"), color: Theme.success)
                            }
                            HStack(spacing: 6) {
                                HStack(spacing: 0) {
                                    Button { model.updateSceneDuration(scene.id, duration: scene.duration - 0.1) } label: {
                                        Image(systemName: "minus").font(.system(size: 9)).frame(width: 24, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    Text(String(format: "%.2fs", scene.duration))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Theme.text)
                                        .frame(maxWidth: .infinity)
                                    Button { model.updateSceneDuration(scene.id, duration: scene.duration + 0.1) } label: {
                                        Image(systemName: "plus").font(.system(size: 9)).frame(width: 24, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bg))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
                                AppButton(title: model.t("compose.inspector.fit"), compact: true) {
                                    model.updateSceneDuration(scene.id, duration: scene.estimatedDuration)
                                }
                            }
                            Hint(text: model.t("compose.inspector.durationHint").replacingOccurrences(of: "{t}", with: String(format: "%.2fs", scene.estimatedDuration)), size: 9)
                        }

                        if let asset = mediaAsset(for: scene), asset.kind == .video, asset.duration > 0 {
                            let maxStart = scene.maxMediaStart(for: asset)
                            let start = min(scene.mediaStartValue, maxStart)
                            VStack(alignment: .leading, spacing: 6) {
                                SectionLabel(text: model.t("compose.inspector.trim"))
                                HStack(spacing: 6) {
                                    HStack(spacing: 0) {
                                        Button { model.updateSceneMediaStart(scene.id, start: start - 0.1) } label: {
                                            Image(systemName: "minus").font(.system(size: 9)).frame(width: 24, height: 26)
                                        }
                                        .buttonStyle(.plain)
                                        Text(String(format: "%.1fs", start))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Theme.text)
                                            .frame(maxWidth: .infinity)
                                        Button { model.updateSceneMediaStart(scene.id, start: start + 0.1) } label: {
                                            Image(systemName: "plus").font(.system(size: 9)).frame(width: 24, height: 26)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bg))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
                                    AppButton(title: model.t("compose.inspector.trimReset"), compact: true) {
                                        model.updateSceneMediaStart(scene.id, start: 0)
                                    }
                                }
                                Slider(
                                    value: Binding(
                                        get: { start },
                                        set: { model.updateSceneMediaStart(scene.id, start: $0) }
                                    ),
                                    in: 0...max(maxStart, 0.01),
                                    step: 0.05
                                )
                                .controlSize(.mini)
                                .tint(Theme.accent)
                                HStack(spacing: 6) {
                                    AppButton(title: model.t("compose.inspector.trimPlay"), systemName: "play.rectangle", compact: true) {
                                        model.playScene(scene.id)
                                    }
                                    AppButton(title: model.t("compose.inspector.trimUsePlayhead"), systemName: "scope", compact: true) {
                                        usePlayheadAsTrimStart(scene)
                                    }
                                    Spacer()
                                }
                                if previousSceneUsingSameMedia(scene) != nil {
                                    AppButton(
                                        title: model.t("compose.inspector.trimContinue"),
                                        systemName: "arrow.uturn.right",
                                        compact: true,
                                        wide: true
                                    ) {
                                        model.continueMediaFromPrevious(scene.id)
                                    }
                                }
                                Hint(text: model.t("compose.inspector.trimHint")
                                    .replacingOccurrences(of: "{total}", with: String(format: "%.1fs", asset.duration))
                                    .replacingOccurrences(of: "{start}", with: String(format: "%.1fs", start))
                                    .replacingOccurrences(of: "{end}", with: String(format: "%.1fs", min(asset.duration, start + scene.duration))), size: 9)
                                if start + scene.duration > asset.duration + 0.05 {
                                    Hint(
                                        text: model.t("compose.inspector.trimExhausted")
                                            .replacingOccurrences(of: "{t}", with: String(format: "%.1fs", start + scene.duration - asset.duration)),
                                        color: Theme.warning,
                                        size: 9
                                    )
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: model.t("compose.inspector.transition"))
                            Picker("", selection: Binding(get: { scene.transition }, set: { model.updateSceneTransition(scene.id, transition: $0) })) {
                                ForEach(TransitionKind.allCases) { transition in
                                    Text(model.t(transition.localizationKey)).tag(transition)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                        }

                        PanelDivider()
                        HStack(spacing: 6) {
                            AppButton(title: model.t("compose.inspector.duplicate"), systemName: "doc.on.doc", compact: true) {
                                model.duplicateScene(scene.id)
                            }
                            AppButton(title: model.t("compose.inspector.delete"), systemName: "trash", kind: .danger, compact: true) {
                                model.deleteScene(scene.id)
                            }
                            Spacer()
                            IconButton(systemName: "arrow.up", help: model.t("compose.scene.moveUp")) { model.moveScene(scene.id, offset: -1) }
                            IconButton(systemName: "arrow.down", help: model.t("compose.scene.moveDown")) { model.moveScene(scene.id, offset: 1) }
                        }
                    }
                    .padding(14)
                }
            } else {
                EmptyState(icon: "slider.horizontal.3", title: model.t("compose.inspector.empty.title"), message: model.t("compose.inspector.empty.message"))
            }

            PanelDivider()
            VStack(spacing: 6) {
                AppButton(title: model.t("compose.toFinish"), systemName: "arrow.right", kind: .primary, wide: true, disabled: model.scenes.isEmpty) {
                    model.goToFinish()
                }
                HStack {
                    Hint(text: sceneListSubtitle, size: 9)
                    Spacer()
                    SaveStatusBadge(state: model.saveState, translate: model.t, size: 9)
                }
            }
            .padding(10)
        }
    }

    private var inspectorSubtitle: String {
        guard let scene = model.selectedScene, let index = model.selectedSceneIndex else {
            return model.t("compose.inspector.subtitleEmpty")
        }
        return "SCENE \(String(format: "%02d", index + 1)) · \(String(format: "%.1fs", scene.duration))"
    }

    /// A/B chips for the hook or CTA beat. Selecting one rewrites the scene in
    /// place so timing and media stay untouched.
    private func variantSection(
        title: String,
        values: [String],
        selected: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                Text("\(values.count)")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            VStack(spacing: 4) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    Button {
                        onSelect(index)
                    } label: {
                        HStack(spacing: 7) {
                            Text("\(index + 1)")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(index == selected ? Theme.accent : Theme.text3)
                                .frame(width: 14)
                            Text(value)
                                .font(.system(size: 10))
                                .foregroundStyle(index == selected ? Theme.text : Theme.text2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if index == selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(index == selected ? Theme.accent.opacity(0.10) : Color.black.opacity(0.2))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(index == selected ? Theme.accent.opacity(0.45) : Theme.stroke, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func mediaPicker(_ scene: Scene) -> some View {
        let product = model.product(for: scene)
        let ready = product?.media.filter { $0.status == .ready } ?? []
        // Every ready source is offered here: the import screen only sets the
        // default selection, and a scene must be able to switch to a source the
        // user skipped there. Selected sources stay in front, and the current
        // pick is hoisted above them.
        var pool = ready.filter(\.isSelected) + ready.filter { !$0.isSelected }
        if let id = scene.mediaID,
           let index = pool.firstIndex(where: { $0.id == id }),
           index > 0 {
            pool.insert(pool.remove(at: index), at: 0)
        }
        // Every source must be reachable. The old 12-item cap silently hid
        // newly added media at the end of a large gallery; the inspector
        // scrolls, so the full list is fine here.
        let media = pool
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(text: model.t("compose.inspector.media"))
                Spacer()
                if let product, model.isRoundup {
                    Badge(text: model.t("compose.inspector.mediaOf")
                        .replacingOccurrences(of: "{name}", with: NarrationText.shortTitle(product.source.resolvedTitle)), color: Theme.text2)
                }
                AppButton(title: model.t("compose.broll.auto"), systemName: "film.stack", kind: .ghost, compact: true) {
                    applyAutoBroll()
                }
                .disabled(model.importProducts.isEmpty)
                .help(model.t("compose.broll.help"))
            }
            if let brollNotice {
                Text(brollNotice)
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.success)
                    .lineLimit(2)
                    .transition(.opacity)
            } else {
                Text(model.t("compose.inspector.mediaHint"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                ForEach(media) { asset in
                    Button {
                        model.updateSceneMedia(scene.id, mediaID: asset.id)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            Group {
                                if asset.kind == .video, let image = model.mediaLibrary.videoThumbnail(for: asset) {
                                    Image(nsImage: image).resizable().scaledToFill()
                                } else if let image = model.mediaLibrary.image(for: asset) {
                                    Image(nsImage: image).resizable().scaledToFill()
                                } else {
                                    Theme.bg
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .aspectRatio(16 / 10, contentMode: .fit)
                            .clipped()
                            HStack(spacing: 3) {
                                Text(asset.kind == .video ? "MP4" : "\(asset.pixelWidth)²")
                                    .font(.system(size: 7.5, design: .monospaced))
                                    .foregroundStyle(Theme.text2)
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.55)))
                                if let usage = sceneUsage(asset) {
                                    Text("S\(usage)")
                                        .font(.system(size: 7.5, design: .monospaced))
                                        .foregroundStyle(Theme.cyan)
                                        .padding(.horizontal, 3)
                                        .padding(.vertical, 1)
                                        .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.55)))
                                }
                            }
                            .padding(3)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .overlay(alignment: .topTrailing) {
                            if !asset.isSelected {
                                Text(model.t("compose.inspector.mediaUnused"))
                                    .font(.system(size: 7.5))
                                    .foregroundStyle(Theme.text2)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.6)))
                                    .padding(3)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(scene.mediaID == asset.id ? Theme.accent.opacity(0.8) : Theme.stroke, lineWidth: scene.mediaID == asset.id ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func heroScaleControl(_ scene: Scene) -> some View {
        if scene.kind != .intro, scene.kind != .outro {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SectionLabel(text: model.t("compose.inspector.mediaFit"))
                    Spacer()
                    AppButton(title: model.t("compose.inspector.mediaFitAll"), compact: true) {
                        model.applyFillsFrameToAllProductScenes(scene.fillsFrameValue)
                    }
                    .help(model.t("compose.inspector.mediaFitAllHint"))
                }
                HStack(spacing: 4) {
                    layoutChip(title: model.t("compose.inspector.mediaFitCard"), selected: !scene.fillsFrameValue) {
                        model.updateSceneFillsFrame(scene.id, fills: false)
                    }
                    layoutChip(title: model.t("compose.inspector.mediaFitFill"), selected: scene.fillsFrameValue) {
                        model.updateSceneFillsFrame(scene.id, fills: true)
                    }
                }
                if scene.fillsFrameValue {
                    Hint(text: model.t("compose.inspector.mediaFitFillHint"), size: 9)
                } else {
                    HStack(spacing: 6) {
                        SectionLabel(text: model.t("compose.inspector.imageScale"))
                        Spacer()
                        Text("\(Int((scene.imageScaleValue * 100).rounded()))%")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.text2)
                        AppButton(title: model.t("compose.inspector.imageScaleReset"), compact: true) {
                            model.updateSceneImageScale(scene.id, scale: 1.0)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { scene.imageScaleValue },
                            set: { model.updateSceneImageScale(scene.id, scale: $0) }
                        ),
                        in: 0.60...1.25,
                        step: 0.05
                    )
                    .controlSize(.mini)
                    .tint(Theme.accent)
                    Hint(text: model.t("compose.inspector.imageScaleHint"), size: 9)
                }
            }
        }
    }

    private func applyAutoBroll() {
        let hasVideo = model.product.map { !BrollPlanner.videos(in: $0).isEmpty } ?? false
        let changed = model.applyAutoBroll()
        let text: String
        if !hasVideo {
            text = model.t("compose.broll.noVideo")
        } else if changed == 0 {
            text = model.t("compose.broll.upToDate")
        } else {
            text = model.t("compose.broll.applied")
                .replacingOccurrences(of: "{count}", with: "\(changed)")
        }
        withAnimation(.easeInOut(duration: 0.15)) { brollNotice = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if brollNotice == text {
                withAnimation { brollNotice = nil }
            }
        }
    }

    private func motionHint(_ motion: MotionKind) -> String {
        switch motion {
        case .none: return model.t("motion.none.hint")
        case .kenBurns: return "1.00 → 1.08 · 0.5s ease-in-out"
        case .punchIn: return "1.00 → 1.04 · 0.25s"
        }
    }

    private func layoutHint(_ layout: SceneLayout?) -> String {
        guard let layout else { return model.t("layout.hint.none") }
        return model.t(layout.hintKey)
    }

    private func layoutChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(selected ? Theme.text : Theme.text3)
                .frame(maxWidth: .infinity)
                .frame(height: 25)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.white.opacity(0.10) : Color.black.opacity(0.2)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: Script footer

    /// Project-level voice selection, kept in the always-visible footer so it
    /// can be changed without selecting a scene. A project that never picked a
    /// voice follows the app-wide active profile. Picking another voice starts
    /// a short audition right away, so the choice can be judged by ear.
    private var projectVoicePicker: some View {
        let storedID = model.project?.voiceProfileID
        let selectedID = model.voiceProfiles.contains(where: { $0.id == storedID }) ? storedID : nil
        let current = model.settingsStore.settings.voiceProfile(id: selectedID)
        return HStack(spacing: 6) {
            Text(model.t("compose.voice.label"))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Theme.text3)
            Menu {
                Button {
                    selectVoice(nil)
                } label: {
                    if selectedID == nil {
                        Label(model.t("compose.voice.follow"), systemImage: "checkmark")
                    } else {
                        Text(model.t("compose.voice.follow"))
                    }
                }
                Divider()
                ForEach(model.voiceProfiles) { profile in
                    Button {
                        selectVoice(profile.id)
                    } label: {
                        if selectedID == profile.id {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform")
                    Text(current?.name ?? model.t("compose.voice.none"))
                        .lineLimit(1)
                        .fontWeight(.semibold)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7, weight: .semibold))
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(selectedID == nil ? Theme.text2 : Theme.text)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selectedID == nil ? Theme.surface : Theme.accent.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(selectedID == nil ? Theme.stroke : Theme.accent.opacity(0.45), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(model.voiceProfiles.isEmpty)
            .help(model.t("compose.voice.hint"))

            voiceAuditionButton
        }
    }

    /// Play/stop for the current voice and script. Preparing covers the model
    /// warm-up so a slow first sample still reads as "working", not "dead".
    private var voiceAuditionButton: some View {
        Button {
            toggleVoiceAudition(profileID: selectedVoiceProfileID)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(voiceAudition.isPlaying ? Theme.accent.opacity(0.18) : Theme.surface)
                RoundedRectangle(cornerRadius: 6)
                    .stroke(voiceAudition.isPlaying ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1)
                if isPreparingAudition {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.6)
                } else {
                    Image(systemName: voiceAudition.isPlaying ? "stop.fill" : "play.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(voiceAudition.isPlaying ? Theme.accent : Theme.text2)
                }
            }
            .frame(width: 26, height: 22)
        }
        .buttonStyle(.plain)
        .disabled(auditionSampleText.isEmpty && !voiceAudition.isPlaying && !isPreparingAudition)
        .help(model.t("compose.voice.audition"))
    }

    private var selectedVoiceProfileID: UUID? {
        let storedID = model.project?.voiceProfileID
        return model.voiceProfiles.contains(where: { $0.id == storedID }) ? storedID : nil
    }

    /// The selected line is the best sample; fall back to the first scene so the
    /// button still works before a scene is picked, and to the test sentence for
    /// an empty script.
    private var auditionSampleText: String {
        let sceneText = (model.selectedScene ?? model.scenes.first)?
            .text
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return sceneText.isEmpty ? model.t("settings.voice.testSentence") : sceneText
    }

    private func selectVoice(_ id: UUID?) {
        cancelVoiceAudition()
        model.updateProjectVoiceProfile(id)
        // Audition the new voice immediately; the model's project is already
        // updated, but the id is passed explicitly so playback cannot race it.
        toggleVoiceAudition(profileID: id)
    }

    private func cancelVoiceAudition() {
        voiceAuditionTask?.cancel()
        voiceAuditionTask = nil
        isPreparingAudition = false
        auditionToken &+= 1
        voiceAudition.stop()
    }

    private func toggleVoiceAudition(profileID: UUID?) {
        if voiceAudition.isPlaying || isPreparingAudition {
            cancelVoiceAudition()
            return
        }
        let text = auditionSampleText
        guard !text.isEmpty else { return }
        auditionToken &+= 1
        let token = auditionToken
        isPreparingAudition = true
        voiceAuditionTask = Task { @MainActor in
            defer {
                // Only the latest attempt may clear shared state; a replaced
                // task must not reset the button for the running one.
                if auditionToken == token {
                    isPreparingAudition = false
                    voiceAuditionTask = nil
                }
            }
            do {
                let result = try await model.synthesizeVoiceSample(text: text, profileID: profileID)
                try Task.checkCancellation()
                voiceAudition.play(url: result.url)
                model.logger.info(
                    "Voice",
                    "voice audition · \(result.engine.rawValue) · \(result.duration)s · fallback=\(result.usedFallback ? "yes" : "no")"
                )
            } catch is CancellationError {
                // A stop or another voice took over.
            } catch {
                guard !Task.isCancelled else { return }
                model.banner = (error as? AppError)
                    ?? AppError(.audio, 99, messageKey: "error.audio.tts", detail: error.localizedDescription)
                model.logger.warn("Voice", "voice audition failed: \(error.localizedDescription)")
            }
        }
    }

    private var scriptFooter: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SectionLabel(text: model.t("compose.script.title"))
                Badge(text: "\(model.scenes.count)", color: Theme.text2)
                Hint(text: model.t("compose.script.hint"), size: 9)
                Spacer()
                projectVoicePicker
                Text(String(format: "%.1fs", model.timeline.totalDuration))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                AppButton(title: model.t("compose.script.copy"), systemName: "doc.on.doc", kind: .ghost, compact: true) {
                    let text = model.scenes.map(\.text).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .disabled(model.scenes.isEmpty)
            }
            .padding(.horizontal, 14)
            .frame(height: 32)

            if model.scenes.isEmpty {
                Text(model.t("compose.script.empty"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.scenes.enumerated()), id: \.element.id) { index, scene in
                            Button {
                                model.selectScene(scene.id)
                            } label: {
                                HStack(spacing: 0) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Theme.text3)
                                        .frame(width: 30, alignment: .leading)
                                    Text(model.t(scene.kind.localizationKey))
                                        .font(.system(size: 9))
                                        .foregroundStyle(Color(hexString: scene.kind.badgeColorHex) ?? Theme.text2)
                                        .frame(width: 56, alignment: .leading)
                                    Text(scene.text)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(model.selectedSceneID == scene.id ? Theme.text : Theme.text2)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if let keyword = scene.keyword, !keyword.isEmpty {
                                        Text(keyword)
                                            .font(.system(size: 9))
                                            .foregroundStyle(Theme.warning)
                                            .frame(width: 90, alignment: .leading)
                                    } else {
                                        Color.clear.frame(width: 90)
                                    }
                                    Text(String(format: "%.1fs", scene.duration))
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(Theme.text3)
                                        .frame(width: 44, alignment: .trailing)
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 22)
                                .background(model.selectedSceneID == scene.id ? Theme.accent.opacity(0.07) : .clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(height: Metrics.footerCompose)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }
}
