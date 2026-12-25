import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - FinishView

struct FinishView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tab: FinishTab = .style
    @State private var showGuides = false
    @State private var showBGMVolume = true
    @State private var voiceStatus: VoiceStatus = .idle
    @State private var showPresetSaveAlert = false
    @State private var presetName = ""
    @State private var presetNotice: String?
    @State private var showStockMusic = false
    @State private var showThumbnailStudio = false
    @State private var showApplyAspectConfirm = false
    @State private var bgmDraft: BGMDraft?

    private enum VoiceStatus: Equatable {
        case idle
        case working(String)
        case ok(String)
        case failed(String)

        var isWorking: Bool {
            if case .working = self { return true }
            return false
        }
    }

    private enum FinishTab: String, CaseIterable, Identifiable {
        case style, script, voice, bgm, io, export
        var id: String { rawValue }
        var localizationKey: String { "finish.tab.\(rawValue)" }
        var icon: String {
            switch self {
            case .style: return "textformat"
            case .script: return "captions.bubble"
            case .voice: return "mic"
            case .bgm: return "music.note"
            case .io: return "film"
            case .export: return "square.and.arrow.down"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                timelinePanel
                center
                subtitleInspector
            }
            bottomTabs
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
        .alert(model.t("finish.style.savePresetTitle"), isPresented: $showPresetSaveAlert) {
            TextField(model.t("finish.style.presetNamePlaceholder"), text: $presetName)
            Button(model.t("common.cancel"), role: .cancel) {
                presetName = ""
            }
            Button(model.t("common.save")) {
                if let preset = model.saveCurrentSubtitlePreset(named: presetName) {
                    flashPresetNotice(model.t("finish.style.saved").replacingOccurrences(of: "{name}", with: preset.name))
                }
                presetName = ""
            }
        } message: {
            Text(model.t("finish.style.savePresetMessage"))
        }
        .sheet(isPresented: $showStockMusic) {
            StockMusicView()
                .environmentObject(model)
        }
        .sheet(item: $bgmDraft) { draft in
            BGMAttributionSheet(
                fileName: URL(fileURLWithPath: draft.path).lastPathComponent,
                title: draft.title,
                creator: draft.creator,
                license: draft.license,
                allowsSkip: draft.isNew,
                onSave: { title, creator, license in
                    saveBGMDraft(draft, title: title, creator: creator, license: license)
                },
                onSkip: {
                    saveBGMDraft(draft, title: "", creator: "", license: "")
                },
                onCancel: {
                    bgmDraft = nil
                }
            )
            .environmentObject(model)
        }
        .sheet(isPresented: $showThumbnailStudio) {
            ThumbnailStudioView()
                .environmentObject(model)
        }
    }

    private func flashPresetNotice(_ text: String) {
        presetNotice = text
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if presetNotice == text { presetNotice = nil }
        }
    }

    // MARK: Timeline

    private var timelinePanel: some View {
        Panel(width: Metrics.leftPanel) {
            PanelHeader(
                title: model.t("finish.timeline.title"),
                subtitle: timelineSubtitle
            ) {
                IconButton(systemName: "plus", help: model.t("compose.scene.add")) {
                    model.addScene()
                }
            }

            if let project = model.project, !project.scenes.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            timelineItem(index: nil, kind: "INTRO", text: model.t("finish.timeline.introText"), duration: 2.0, icon: "sparkles")
                            ForEach(Array(project.scenes.enumerated()), id: \.element.id) { index, scene in
                                timelineItem(index: index, kind: model.t(scene.kind.localizationKey).uppercased(), text: scene.text, duration: scene.duration, icon: nil)
                                    .id(scene.id)
                            }
                            timelineItem(index: nil, kind: "OUTRO", text: model.t("finish.timeline.outroText"), duration: 2.5, icon: "film")
                            HStack(spacing: 6) {
                                SectionLabel(text: model.t("finish.timeline.audio"))
                                Rectangle().fill(Theme.stroke).frame(height: 1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                            bgmRow
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: model.selectedSceneID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                PanelDivider()
                VStack(spacing: 5) {
                    HStack {
                        SectionLabel(text: model.t("finish.timeline.length"))
                        Spacer()
                        Text(String(format: "%.1fs", project.totalDuration))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.text2)
                        Text("/ 60s")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                    ThinProgress(value: min(project.totalDuration / 60, 1), color: project.totalDuration <= 60 ? Theme.success : Theme.warning, height: 3)
                    HStack {
                        Text(model.t("finish.timeline.meter"))
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                        Spacer()
                        Text(project.totalDuration <= 60 ? model.t("finish.timeline.onTarget") : model.t("finish.timeline.overTarget"))
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(project.totalDuration <= 60 ? Theme.success : Theme.warning)
                    }
                }
                .padding(10)
            } else {
                EmptyState(
                    icon: "film",
                    title: model.t("finish.empty.title"),
                    message: model.t("finish.empty.message"),
                    actionTitle: model.t("finish.empty.action"),
                    action: { model.step = .importStep }
                )
            }
        }
    }

    private var timelineSubtitle: String {
        guard let project = model.project, !project.scenes.isEmpty else { return model.t("finish.timeline.subtitleEmpty") }
        return model.t("finish.timeline.subtitle")
            .replacingOccurrences(of: "{n}", with: "\(project.scenes.count)")
    }

    private func timelineItem(index: Int?, kind: String, text: String, duration: Double, icon: String?) -> some View {
        let isSelected = index != nil && model.selectedSceneID == model.project?.scenes[index!].id
        return Button {
            if let index, let scene = model.project?.scenes[index] {
                model.selectScene(scene.id)
            }
        } label: {
            HStack(spacing: 7) {
                Rectangle()
                    .fill(isSelected ? Theme.accent : .clear)
                    .frame(width: 2, height: 36)
                    .clipShape(Capsule())
                Text(index == nil ? (kind == "INTRO" ? "I" : "O") : String(format: "%02d", index! + 1))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(isSelected ? Theme.text2 : Theme.text3)
                    .frame(width: 16)
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.elevated)
                    if let icon {
                        Image(systemName: icon).font(.system(size: 9)).foregroundStyle(Theme.text3)
                    } else if let index, let scene = model.project?.scenes[index],
                              let asset = model.mediaAsset(for: scene),
                              let image = asset.kind == .video ? model.mediaLibrary.videoThumbnail(for: asset) : model.mediaLibrary.image(for: asset) {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(Theme.text3)
                    }
                }
                .frame(width: 40, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(kind)
                            .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                        Text(text)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(isSelected ? Theme.text : Theme.text2)
                            .lineLimit(1)
                    }
                    Text(text)
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(String(format: "%.1fs", duration))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            .padding(.trailing, 8)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? Color.white.opacity(0.055) : .clear))
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bgmRow: some View {
        HStack(spacing: 7) {
            Image(systemName: "music.note")
                .font(.system(size: 11))
                .foregroundStyle(Theme.text3)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.project?.bgm.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? model.t("finish.bgm.none"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(1)
                Text(model.project?.bgm == nil ? model.t("finish.bgm.addHint") : model.t("finish.bgm.duck"))
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
            if model.project?.bgm != nil {
                Badge(text: "LOOP", color: Theme.success)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
    }

    // MARK: Center

    private var center: some View {
        Group {
            if let project = model.project, let scene = model.selectedScene {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.text3)
                        Text(model.t("finish.preview.title"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.text2)
                        Badge(text: model.aspect.label, color: Theme.accent)
                        Text(model.t("finish.preview.ratioHint"))
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                            .help(model.t("export.aspect.guidance"))
                        Spacer()
                        AppButton(title: model.t("finish.guides"), systemName: showGuides ? "eye.fill" : "eye", kind: .ghost, compact: true) {
                            showGuides.toggle()
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 32)

                    PreviewCanvas(
                        project: project,
                        scene: scene,
                        aspect: model.aspect,
                        mediaLibrary: model.mediaLibrary,
                        localProgress: localProgress,
                        sceneIndex: model.selectedSceneIndex ?? 0,
                        sceneCount: project.scenes.count,
                        showGuides: showGuides,
                        safeZoneInset: model.settingsStore.settings.safeZoneInset,
                        isSubtitleSelected: true,
                        isEditable: true,
                        isActive: !model.isExporting,
                        channelName: model.settingsStore.settings.channelName,
                        onSubtitleMove: { model.setSubtitlePosition($0) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 2)

                    transport
                        .padding(.horizontal, 18)
                        .padding(.vertical, 4)

                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                        Text(model.t("finish.preview.dragHint"))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                        Spacer()
                        Text(String(format: "%.2f, %.2f", project.subtitle.position(for: model.aspect).x,
                                    project.subtitle.position(for: model.aspect).y))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                }
            } else {
                EmptyState(
                    icon: "film",
                    title: model.t("finish.empty.title"),
                    message: model.t("finish.empty.message"),
                    actionTitle: model.t("finish.empty.action"),
                    action: { model.step = .importStep }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x0E0E14), Theme.bg], startPoint: .top, endPoint: .bottom))
    }

    private var localProgress: Double {
        guard let timed = model.timeline.scene(at: model.playhead) else { return 0 }
        return min(max((model.playhead - timed.start) / max(timed.duration, 0.001), 0), 1)
    }

    /// Project output folder (or the current default) with a `~` prefix,
    /// so the export destination is visible before clicking Export.
    private var exportFolderDisplay: String {
        let path = model.project?.outputFolder ?? model.settingsStore.settings.outputFolder
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~/" + String(path.dropFirst(home.count + 1)) }
        return path
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button {
                model.togglePlayback()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            if model.isPreparingVoicePreview {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                    .frame(width: 14, height: 14)
                    .help(model.t("compose.transport.voicePreparing"))
            }
            Text(TimelineBuilder.timecode(model.playhead))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text2)
                .frame(width: 46, alignment: .trailing)
            Slider(
                value: Binding(get: { model.playhead }, set: { model.seek(to: $0) }),
                in: 0...max(model.timeline.totalDuration, 0.01)
            )
            .controlSize(.mini)
            .tint(Theme.accent)
            Text(TimelineBuilder.timecode(model.timeline.totalDuration))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
            Badge(text: "540p", color: Theme.text2)
        }
        .frame(height: 28)
        .disabled(model.isExporting)
    }

    // MARK: Subtitle inspector

    private var subtitleInspector: some View {
        Panel(width: Metrics.rightPanel) {
            PanelHeader(
                title: model.t("finish.inspector.title"),
                subtitle: inspectorSubtitle
            ) {
                Badge(text: model.t("finish.inspector.aspectOnly").replacingOccurrences(of: "{r}", with: model.aspect.label), color: Theme.cyan)
            }

            if let project = model.project, model.selectedScene != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.cyan)
                            Text(model.t("finish.inspector.scopeNote"))
                                .font(.system(size: 8.5))
                                .foregroundStyle(Theme.text3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.cyan.opacity(0.05)))

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SectionLabel(text: model.t("finish.inspector.wordByWord"))
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { model.project?.subtitle.wordByWord ?? false },
                                    set: { model.setWordByWord($0) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                            }
                            if project.subtitle.wordByWord {
                                HStack(spacing: 6) {
                                    Text(model.t("finish.inspector.wordsPerCaption"))
                                        .font(.system(size: 9))
                                        .foregroundStyle(Theme.text2)
                                    Picker("", selection: Binding(
                                        get: { model.project?.subtitle.wordsPerCaption ?? 1 },
                                        set: { model.setWordsPerCaption($0) }
                                    )) {
                                        Text("1").tag(1)
                                        Text("2").tag(2)
                                        Text("3").tag(3)
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                    .controlSize(.mini)
                                    .frame(width: 96)
                                    Spacer()
                                }
                            }
                            Hint(text: model.t("finish.inspector.wordByWordHint"), size: 8.5)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SectionLabel(text: model.t("finish.inspector.position"))
                                Spacer()
                                AppButton(title: model.t("finish.inspector.reset"), kind: .ghost, compact: true) {
                                    model.resetSubtitlePosition()
                                }
                            }
                            HStack(spacing: 5) {
                                Image(systemName: "circle.fill").font(.system(size: 4)).foregroundStyle(Theme.accent)
                                Text(model.t("finish.inspector.positionCtx").replacingOccurrences(of: "{r}", with: model.aspect.label).replacingOccurrences(of: "{o}", with: model.aspect == .landscape ? "9:16" : "16:9"))
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(Theme.text3)
                                    .lineLimit(2)
                            }
                            RangeRow(
                                label: "X",
                                value: Binding(
                                    get: { model.project?.subtitle.position(for: model.aspect).x ?? 0.5 },
                                    set: { x in
                                        var p = model.project?.subtitle.position(for: model.aspect) ?? model.aspect.defaultSubtitlePosition
                                        p.x = x
                                        model.setSubtitlePosition(p)
                                    }
                                ),
                                range: 0.12...0.88,
                                step: 0.01,
                                display: { String(format: "%.0f%%", $0 * 100) }
                            )
                            RangeRow(
                                label: "Y",
                                value: Binding(
                                    get: { model.project?.subtitle.position(for: model.aspect).y ?? 0.8 },
                                    set: { y in
                                        var p = model.project?.subtitle.position(for: model.aspect) ?? model.aspect.defaultSubtitlePosition
                                        p.y = y
                                        model.setSubtitlePosition(p)
                                    }
                                ),
                                range: 0.55...0.94,
                                step: 0.01,
                                display: { String(format: "%.0f%%", $0 * 100) }
                            )
                            AppButton(title: model.t("finish.inspector.copyPosition").replacingOccurrences(of: "{r}", with: model.aspect == .landscape ? "9:16" : "16:9"), systemName: "doc.on.doc", compact: true, wide: true) {
                                model.copyPositionToOtherAspect()
                            }
                        }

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

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                SectionLabel(text: model.t("finish.inspector.gap"), color: Color(hex: 0xD9C76B))
                                Badge(text: "P0", color: Theme.warning)
                                Spacer()
                                Text("\(Int(project.subtitle.style(for: model.aspect).outlineGap))px")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Theme.text2)
                            }
                            Slider(
                                value: Binding(
                                    get: { model.project?.subtitle.style(for: model.aspect).outlineGap ?? 4 },
                                    set: { value in model.updateSubtitleStyle { $0.outlineGap = value.rounded() } }
                                ),
                                in: 0...12,
                                step: 1
                            )
                            .controlSize(.mini)
                            .tint(Theme.warning)
                            Hint(text: model.t("finish.inspector.gapHint"), size: 8.5)
                        }
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.warning.opacity(0.035)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.warning.opacity(0.12), lineWidth: 1))

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.cyan)
                            Text(model.t("finish.inspector.inkNote"))
                                .font(.system(size: 8.5))
                                .foregroundStyle(Theme.text3)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.cyan.opacity(0.05)))
                    }
                    .padding(12)
                }
            } else {
                EmptyState(icon: "textformat", title: model.t("finish.inspector.empty.title"), message: model.t("finish.inspector.empty.message"))
            }

            PanelDivider()
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SectionLabel(text: model.t("export.aspect.label"))
                        Spacer()
                        Text(model.t("export.aspect.hint"))
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.text3)
                    }
                    SegmentedControl(
                        items: ExportAspectChoice.allCases,
                        title: { choice in
                            if choice == .current {
                                return "\(model.t(choice.localizationKey)) \(model.aspect.label)"
                            }
                            return model.t(choice.localizationKey)
                        },
                        selection: $model.exportAspectChoice,
                        compact: true
                    )
                    Text(model.t("export.aspect.guidance"))
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.text3)
                        Text(model.t("export.aspect.output")
                            .replacingOccurrences(of: "{path}", with: exportFolderDisplay))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.text2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .help(model.t("export.aspect.outputHelp"))
                }
                if let variants = model.project?.variants,
                   variants.combinations.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: Binding(
                            get: { model.project?.variants?.exportAllCombinations ?? false },
                            set: { model.setExportAllVariants($0) }
                        )) {
                            Text(model.t("export.variants.toggle"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.text2)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(Theme.accent)
                        Hint(
                            text: model.t("export.variants.hint")
                                .replacingOccurrences(of: "{n}", with: "\(variants.combinations.count)"),
                            size: 8.5
                        )
                    }
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.accent.opacity(0.15), lineWidth: 1))
                }
                HStack(spacing: 6) {
                    AppButton(
                        title: model.isPreparingVoicePreview
                            ? model.t("compose.transport.voicePreparing")
                            : model.isPlaying
                                ? model.t("finish.testPlayback.stop")
                                : model.t("finish.testPlayback"),
                        systemName: model.isPlaying ? "stop.fill" : "play.fill",
                        compact: true,
                        wide: true,
                        disabled: model.scenes.isEmpty
                    ) {
                        if model.isPreparingVoicePreview {
                            model.pause()
                        } else {
                            model.togglePlayback()
                        }
                    }
                    AppButton(title: model.t("toolbar.export"), systemName: "square.and.arrow.down", kind: .primary, compact: true, wide: true, disabled: !model.canExport) {
                        model.startExport()
                    }
                }
                HStack {
                    Hint(text: model.t("finish.inspector.savedPerRatio"), size: 8.5)
                    Spacer()
                    Circle().fill(Theme.success).frame(width: 5, height: 5)
                }
            }
            .padding(10)
        }
    }

    private var inspectorSubtitle: String {
        guard let index = model.selectedSceneIndex else { return model.t("finish.inspector.subtitleEmpty") }
        return "SCENE \(String(format: "%02d", index + 1)) · \(model.aspect.label)"
    }

    // MARK: Bottom tabs

    private var bottomTabs: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(FinishTab.allCases) { item in
                    Button {
                        tab = item
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.icon).font(.system(size: 10))
                            Text(model.t(item.localizationKey)).font(.system(size: 10, weight: tab == item ? .semibold : .medium))
                            if item == .script {
                                Badge(text: "\(model.scenes.count)", color: Theme.text2)
                                    .scaleEffect(0.85)
                            }
                        }
                        .foregroundStyle(tab == item ? Theme.text : Theme.text3)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            VStack(spacing: 0) {
                                Spacer()
                                Rectangle().fill(tab == item ? Theme.accent : .clear).frame(height: 2)
                            }
                        )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                SaveStatusBadge(state: model.saveState, translate: model.t, size: 8.5)
            }
            .padding(.horizontal, 10)
            .frame(height: 31)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }

            Group {
                switch tab {
                case .style: stylePanel
                case .script: scriptPanel
                case .voice: voicePanel
                case .bgm: bgmPanel
                case .io: ioPanel
                case .export: exportPanel
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(height: Metrics.footerFinish)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
        .clipped()
    }

    private var stylePanel: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    SectionLabel(text: model.t("finish.style.presets"))
                    Spacer()
                    Text(model.t("finish.style.presetsHint"))
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.text3)
                }
                HStack(spacing: 6) {
                    ForEach(StylePreset.all) { preset in
                        presetCard(preset)
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: "info.circle").font(.system(size: 8)).foregroundStyle(Theme.text3)
                    Text(model.t("finish.style.presetNote"))
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.text3)
                }

                HStack(spacing: 6) {
                    SectionLabel(text: model.t("finish.style.myPresets"))
                    Spacer()
                    if let notice = presetNotice {
                        Text(notice)
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.success)
                            .lineLimit(1)
                    }
                    AppButton(title: model.t("finish.style.savePreset"), systemName: "square.and.arrow.down", kind: .ghost, compact: true) {
                        presetName = ""
                        showPresetSaveAlert = true
                    }
                    .help(model.t("finish.style.savePresetHelp"))
                    AppButton(title: model.t("finish.style.importPreset"), systemName: "square.and.arrow.down.on.square", kind: .ghost, compact: true) {
                        if let preset = model.importSubtitlePresetPanel() {
                            flashPresetNotice(model.t("finish.style.imported").replacingOccurrences(of: "{name}", with: preset.name))
                        }
                    }
                    .help(model.t("finish.style.importPresetHelp"))
                }

                if model.subtitlePresets.isEmpty {
                    Text(model.t("finish.style.noPresets"))
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.text3)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(model.subtitlePresets) { preset in
                                customPresetChip(preset)
                            }
                        }
                    }
                }
            }
            .frame(width: 520)

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel(text: model.t("finish.style.allSubtitles"))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 6) {
                    styleSlider(model.t("finish.style.size"), keyPath: \.fontSize, range: 32...96, step: 1, suffix: "px")
                    styleSlider(model.t("finish.style.outline"), keyPath: \.outlineWidth, range: 0...16, step: 1, suffix: "px")
                    styleSlider(model.t("finish.style.gap"), keyPath: \.outlineGap, range: 0...12, step: 1, suffix: "px")
                    styleSlider(model.t("finish.style.shadow"), keyPath: \.shadowRadius, range: 0...24, step: 1, suffix: "px")
                    styleSlider(model.t("finish.style.maxWidth"), keyPath: \.maxWidthRatio, range: 0.60...0.98, step: 0.01, suffix: "%", scale: 100)
                    styleSlider(model.t("finish.style.lineHeight"), keyPath: \.lineHeight, range: 1.0...1.4, step: 0.01, suffix: "", format: "%.2f")
                }
                overlayControls
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    SectionLabel(text: model.t("finish.style.pronunciation"))
                    Spacer()
                    Badge(
                        text: model.settingsStore.settings.ttsNormalizationEnabled
                            ? model.t("finish.style.applied")
                            : model.t("finish.style.dictionaryOff"),
                        color: model.settingsStore.settings.ttsNormalizationEnabled ? Theme.success : Theme.warning
                    )
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(dictionaryPreview) { entry in
                        HStack(spacing: 5) {
                            Text(entry.source)
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.text2)
                                .lineLimit(1)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 7))
                                .foregroundStyle(Theme.text3)
                            Text(entry.spoken)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.cyan)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if !entry.example.isEmpty {
                                Text(entry.example)
                                    .font(.system(size: 8))
                                    .foregroundStyle(Theme.text3)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if dictionaryPreview.isEmpty {
                        Text(model.t("settings.voice.dictionaryEmpty"))
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                    }
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.elevated))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
                Text(model.t("finish.style.pronunciationNote"))
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.text3)
            }
            .frame(width: 210)
        }
    }

    private var dictionaryPreview: [PronunciationEntry] {
        Array(model.settingsStore.settings.pronunciationEntries.prefix(3))
    }

    private var overlayStyle: OverlayStyle {
        model.project?.overlay?.style ?? .minimal
    }

    /// Output-graphics controls live next to the caption sliders because both
    /// change exported pixels, not editor chrome.
    private var overlayControls: some View {
        HStack(spacing: 8) {
            Text(model.t("finish.overlay.title"))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Theme.text3)
                .help(model.t("finish.overlay.help"))
            SegmentedControl(
                items: OverlayStyle.allCases,
                title: { model.t($0.localizationKey) },
                selection: Binding(
                    get: { overlayStyle },
                    set: { model.setOverlayStyle($0) }
                ),
                compact: true
            )
            if overlayStyle == .banner {
                Toggle(isOn: Binding(
                    get: { model.project?.overlay?.showsCallouts ?? true },
                    set: { value in model.updateOverlay { $0.showsCallouts = value } }
                )) {
                    Text(model.t("finish.overlay.callouts"))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.text2)
                }
                .toggleStyle(.checkbox)
                .controlSize(.mini)

                TextField(
                    model.t("finish.overlay.pricePlaceholder"),
                    text: Binding(
                        get: { model.project?.overlay?.priceTemplate ?? "{price}" },
                        set: { value in model.updateOverlay { $0.priceTemplate = value } }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 9))
                .padding(.horizontal, 6)
                .frame(height: 22)
                .frame(maxWidth: 190)
                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.stroke, lineWidth: 1))
                .help(model.t("finish.overlay.priceHelp"))
            }
            Spacer(minLength: 0)
        }
        .frame(height: 24)
    }

    private func customPresetChip(_ preset: SubtitlePreset) -> some View {
        HStack(spacing: 2) {
            Button {
                model.applySubtitlePreset(preset.id)
                flashPresetNotice(model.t("finish.style.appliedPreset").replacingOccurrences(of: "{name}", with: preset.name))
            } label: {
                Text(preset.name)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .padding(.leading, 7)
            }
            .buttonStyle(.plain)
            .help(model.t("finish.style.applyPresetHelp"))

            IconButton(systemName: "square.and.arrow.up", help: model.t("finish.style.sharePreset")) {
                model.exportSubtitlePreset(preset.id)
            }
            IconButton(systemName: "xmark", help: model.t("finish.style.deletePreset")) {
                model.deleteSubtitlePreset(preset.id)
                flashPresetNotice(model.t("finish.style.deleted").replacingOccurrences(of: "{name}", with: preset.name))
            }
        }
        .padding(.trailing, 2)
        .frame(height: 24)
        .background(Capsule().fill(Theme.elevated))
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
    }

    private func presetCard(_ preset: StylePreset) -> some View {
        let selected = model.project?.stylePresetID == preset.id
        return Button {
            model.setStylePreset(preset.id)
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(Theme.bg)
                    Text(model.t(preset.sampleKey))
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(3)
                }
                .frame(height: 27)
                HStack(spacing: 4) {
                    Text(model.t(preset.nameKey))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.accent)
                    }
                }
                Text(model.t(preset.detailKey))
                    .font(.system(size: 7.5))
                    .foregroundStyle(Theme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(6)
            .frame(width: 125)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.accent.opacity(0.08) : Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(selected ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func styleSlider(_ label: String, keyPath: WritableKeyPath<SubtitleStyle, Double>, range: ClosedRange<Double>, step: Double, suffix: String, scale: Double = 1, format: String = "%.0f") -> some View {
        let current = model.project?.subtitle.style(for: model.aspect)[keyPath: keyPath] ?? 0
        return RangeRow(
            label: label,
            value: Binding(
                get: { model.project?.subtitle.style(for: model.aspect)[keyPath: keyPath] ?? current },
                set: { value in model.updateSubtitleStyle { $0[keyPath: keyPath] = value } }
            ),
            range: range,
            step: step,
            display: { String(format: format, $0 * scale) + suffix }
        )
    }

    private var scriptPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let project = model.project,
                   project.planHooks?.isEmpty == false || project.planCTAs?.isEmpty == false {
                    gadgetcutVariantReference(project)
                }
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
                                .frame(width: 58, alignment: .leading)
                            Text(scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? model.t("finish.script.empty")
                                : scene.text)
                                .font(.system(size: 10.5))
                                .foregroundStyle(
                                    scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? Theme.warning
                                        : (model.selectedSceneID == scene.id ? Theme.text : Theme.text2)
                                )
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(scene.keyword ?? "—")
                                .font(.system(size: 9))
                                .foregroundStyle(scene.keyword == nil ? Theme.text3 : Theme.warning)
                                .frame(width: 90, alignment: .leading)
                            Text(String(format: "%.1fs", scene.duration))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.text3)
                                .frame(width: 44, alignment: .trailing)
                        }
                        .padding(.horizontal, 4)
                        .frame(height: 23)
                        .background(model.selectedSceneID == scene.id ? Theme.accent.opacity(0.07) : .clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                }
            }
        }
    }

    /// gadgetcut_plan hooks/CTAs stay reference-only until the user applies one. Applying
    /// changes only that scene's wording; timing, media and other scenes stay.
    private func gadgetcutVariantReference(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                SectionLabel(text: model.t("finish.gadgetcut_plan.variants.title"))
                Badge(text: model.t("finish.gadgetcut_plan.badge"), color: Theme.accent)
                Spacer()
            }
            Hint(text: model.t("finish.gadgetcut_plan.variants.hint"), size: 8.5)
                .fixedSize(horizontal: false, vertical: true)
            if let hooks = project.planHooks, !hooks.isEmpty {
                gadgetcutVariantGroup(
                    title: model.t("finish.gadgetcut_plan.hooks"),
                    items: hooks,
                    isActive: { index, text in
                        project.scenes.first(where: { $0.effectiveRole == .hook })?.text == text
                            && project.variants?.selectedHook == index
                    },
                    apply: { model.applyGadgetcutHook(at: $0) }
                )
            }
            if let ctas = project.planCTAs, !ctas.isEmpty {
                gadgetcutVariantGroup(
                    title: model.t("finish.gadgetcut_plan.ctas"),
                    items: ctas,
                    isActive: { index, text in
                        project.scenes.first(where: { $0.effectiveRole == .cta })?.text == text
                            && project.variants?.selectedCTA == index
                    },
                    apply: { model.applyGadgetcutCTA(at: $0) }
                )
            }
        }
        .padding(10)
        .frame(maxWidth: 860, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.accent.opacity(0.4), lineWidth: 1))
    }

    private func gadgetcutVariantGroup(
        title: String,
        items: [String],
        isActive: @escaping (Int, String) -> Bool,
        apply: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Theme.text3)
            ForEach(Array(items.enumerated()), id: \.offset) { index, text in
                HStack(spacing: 6) {
                    Text("\(index + 1)")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                        .frame(width: 16, alignment: .leading)
                    Text(text)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isActive(index, text) {
                        Badge(text: model.t("finish.gadgetcut_plan.active"), color: Theme.success)
                            .scaleEffect(0.85)
                    }
                    AppButton(title: model.t("finish.gadgetcut_plan.apply"), systemName: "arrow.down.doc", kind: .standard, compact: true) {
                        apply(index)
                    }
                    .help(model.t("finish.gadgetcut_plan.apply.help"))
                }
            }
        }
    }

    private var voicePanel: some View {
        let report = voiceReport
        let canTest = report.isReady || model.settingsStore.settings.ttsFallbackEnabled
        let modelResolved = report.resolvedModelPath != nil
        return HStack(alignment: .top, spacing: 14) {
            informationCard(
                title: model.t("finish.voice.model"),
                value: URL(fileURLWithPath: report.resolvedModelPath ?? report.configuredModelPath).lastPathComponent,
                detail: report.resolvedModelPath ?? report.configuredModelPath,
                badge: !modelResolved
                    ? model.t("finish.voice.missing")
                    : (report.usesFallbackModel ? model.t("finish.voice.fallbackBadge") : model.t("finish.voice.found")),
                ok: modelResolved && !report.usesFallbackModel
            )
            .help(model.t("finish.voice.configuredPath").replacingOccurrences(of: "{path}", with: report.configuredModelPath))

            informationCard(
                title: model.t("finish.voice.ref"),
                value: URL(fileURLWithPath: report.refAudioPath).lastPathComponent,
                detail: report.refAudioPath,
                badge: report.refAudioExists ? model.t("finish.voice.found") : model.t("finish.voice.missing"),
                ok: report.refAudioExists
            )
            .help(report.refAudioPath)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SectionLabel(text: model.t("finish.voice.playback"))
                    Spacer()
                    projectVoiceMenu
                    Badge(
                        text: report.isReady
                            ? model.t("finish.voice.ready")
                            : (model.settingsStore.settings.ttsFallbackEnabled ? model.t("finish.voice.fallbackBadge") : model.t("finish.voice.setupNeeded")),
                        color: report.isReady ? Theme.success : Theme.warning
                    )
                }
                HStack(spacing: 5) {
                    statusChip(model.t("finish.voice.venv"), ok: report.pythonPath != nil)
                    statusChip(model.t("finish.voice.script"), ok: report.scriptPath != nil)
                    statusChip(
                        model.t("finish.voice.refText"),
                        ok: report.refTextExists || !report.refTextRequired
                    )
                    if emptyScriptCount > 0 {
                        Badge(
                            text: model.t("finish.voice.emptyScripts")
                                .replacingOccurrences(of: "{count}", with: "\(emptyScriptCount)"),
                            color: Theme.warning
                        )
                        .help(model.t("finish.voice.emptyScriptsHint"))
                        .scaleEffect(0.85)
                    }
                }
                Text(voiceTitle(report))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(voiceStatus.isWorking ? Theme.accent : Theme.text2)
                    .lineLimit(1)
                Text(voiceDetail(report))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    AppButton(
                        title: model.t("finish.voice.test"),
                        systemName: "waveform",
                        kind: .primary,
                        compact: true,
                        disabled: voiceStatus.isWorking || !canTest
                    ) {
                        synthesizePreview(text: model.t("settings.voice.testSentence"))
                    }
                    .help(canTest ? model.t("finish.voice.test.help") : model.t("finish.voice.test.helpMissing"))

                    if let scene = model.selectedScene, !scene.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        AppButton(
                            title: model.t("finish.voice.scenePreview"),
                            systemName: "play.circle",
                            kind: .ghost,
                            compact: true,
                            disabled: voiceStatus.isWorking || !canTest
                        ) {
                            synthesizePreview(text: scene.text)
                        }
                        .help(model.t("finish.voice.scenePreview.help"))
                    }
                    if voiceStatus.isWorking {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var voiceReport: TTSService.SetupReport {
        TTSService().setupReport(configuration: model.voiceConfiguration)
    }

    /// Scenes with no script produce no narration clip, which is what makes a
    /// preview sound like random silence. Counted here so the voice panel can
    /// say it outright instead of leaving the user guessing.
    private var emptyScriptCount: Int {
        model.scenes.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    /// Project voice selection, mirrored from the compose footer so the voice
    /// can be changed while judging the preview without leaving 다듬기.
    private var projectVoiceMenu: some View {
        let storedID = model.project?.voiceProfileID
        let selectedID = model.voiceProfiles.contains(where: { $0.id == storedID }) ? storedID : nil
        let current = model.settingsStore.settings.voiceProfile(id: selectedID)
        return Menu {
            Button {
                model.updateProjectVoiceProfile(nil)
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
                    model.updateProjectVoiceProfile(profile.id)
                } label: {
                    if selectedID == profile.id {
                        Label(profile.name, systemImage: "checkmark")
                    } else {
                        Text(profile.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "waveform")
                    .font(.system(size: 8))
                Text(current?.name ?? model.t("compose.voice.none"))
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 6, weight: .semibold))
            }
            .foregroundStyle(selectedID == nil ? Theme.text2 : Theme.accent)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(model.voiceProfiles.isEmpty)
        .help(model.t("finish.voice.projectPick"))
    }

    private func voiceTitle(_ report: TTSService.SetupReport) -> String {
        switch voiceStatus {
        case .working:
            return model.t("finish.voice.testing")
        case .ok:
            return report.isReady ? report.engine.displayName : model.t("finish.voice.fallbackBadge")
        case .failed:
            return model.t("finish.voice.failed")
        case .idle:
            if report.isReady { return report.engine.displayName }
            return model.settingsStore.settings.ttsFallbackEnabled
                ? model.t("finish.voice.fallbackBadge")
                : model.t("finish.voice.setupNeeded")
        }
    }

    private func voiceDetail(_ report: TTSService.SetupReport) -> String {
        switch voiceStatus {
        case .working:
            return model.t("finish.voice.testingDetail")
        case .ok(let text), .failed(let text):
            return text
        case .idle:
            if report.isReady { return model.t("finish.voice.readyDetail") }
            if !report.missingKeys.isEmpty {
                let missing = report.missingKeys.map(missingLabel).joined(separator: ", ")
                return model.t("finish.voice.missingDetail").replacingOccurrences(of: "{items}", with: missing)
            }
            return model.settingsStore.settings.ttsFallbackEnabled
                ? model.t("finish.voice.fallbackDetail")
                : model.t("finish.voice.setupDetail")
        }
    }

    private func missingLabel(_ key: String) -> String {
        switch key {
        case "model": return model.t("finish.voice.model")
        case "venv": return model.t("finish.voice.venv")
        case "script": return model.t("finish.voice.script")
        case "refAudio": return model.t("finish.voice.ref")
        case "refText": return model.t("finish.voice.refText")
        default: return key
        }
    }

    private func statusChip(_ title: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: ok ? "checkmark" : "exclamationmark")
                .font(.system(size: 7, weight: .bold))
            Text(title).font(.system(size: 8, weight: .medium))
        }
        .foregroundStyle(ok ? Theme.success : Theme.warning)
        .padding(.horizontal, 5)
        .frame(height: 16)
        .background(RoundedRectangle(cornerRadius: 4).fill((ok ? Theme.success : Theme.warning).opacity(0.10)))
    }

    private func synthesizePreview(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            voiceStatus = .failed(model.t("finish.voice.emptyScene"))
            return
        }
        voiceStatus = .working(model.t("finish.voice.testing"))
        Task { @MainActor in
            let started = Date()
            do {
                let result = try await model.synthesizeVoicePreview(text: trimmed)
                let wall = Date().timeIntervalSince(started)
                let duration = String(format: "%.1fs", result.duration)
                let message: String
                if result.usedFallback {
                    message = String(format: model.t("finish.voice.status.say"), duration)
                } else if result.engine == .voxcpm2 {
                    message = String(
                        format: model.t("finish.voice.status.vox"),
                        duration,
                        String(format: "%.1fs", wall)
                    )
                } else {
                    message = String(
                        format: model.t("finish.voice.status.qwen"),
                        duration,
                        String(format: "%.1fs", wall)
                    )
                }
                voiceStatus = .ok(message)
                model.logger.info(
                    "Voice",
                    String(format: "preview %@ · %.1fs audio · %.1fs wall · fallback=%@",
                           result.engine.rawValue, result.duration, wall, result.usedFallback ? "yes" : "no")
                )
            } catch {
                let message = (error as? AppError).map(model.localizedError) ?? error.localizedDescription
                voiceStatus = .failed(model.t("finish.voice.failedDetail").replacingOccurrences(of: "{error}", with: message))
                model.logger.warn("Voice", "preview failed: \(error.localizedDescription)")
            }
        }
    }

    private func informationCard(title: String, value: String, detail: String, badge: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                Badge(text: badge, color: ok ? Theme.success : Theme.warning)
            }
            Text(value)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Text(detail)
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(8)
        .frame(width: 245)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
    }

    private var bgmPanel: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: model.t("finish.bgm.file"))
                HStack(spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.text3)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.elevated))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.project?.bgm.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? model.t("finish.bgm.none"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        if let bgm = model.project?.bgm, !attributionLine(bgm).isEmpty {
                            Text(attributionLine(bgm))
                                .font(.system(size: 8.5))
                                .foregroundStyle(Theme.text3)
                                .lineLimit(1)
                        } else {
                            Text(model.t("finish.bgm.license"))
                                .font(.system(size: 8.5))
                                .foregroundStyle(Theme.text3)
                        }
                    }
                    Spacer()
                    if model.project?.bgm != nil {
                        IconButton(
                            systemName: "info.circle",
                            help: model.t("finish.bgm.meta.editHelp")
                        ) {
                            guard let bgm = model.project?.bgm else { return }
                            bgmDraft = BGMDraft(
                                path: bgm.path,
                                isNew: false,
                                title: bgm.title ?? "",
                                creator: bgm.creator ?? "",
                                license: bgm.license ?? ""
                            )
                        }
                    }
                }
                HStack(spacing: 6) {
                    AppButton(title: model.t("finish.bgm.choose"), systemName: "folder", compact: true) {
                        pickBGM()
                    }
                    AppButton(title: model.t("finish.bgm.catalog"), systemName: "music.note.list", kind: .ghost, compact: true) {
                        showStockMusic = true
                    }
                    .help(model.t("finish.bgm.catalogHelp"))
                    if model.project?.bgm != nil {
                        AppButton(title: model.t("common.remove"), systemName: "xmark", kind: .ghost, compact: true) {
                            model.setBGM(nil)
                        }
                    }
                }
            }
            .frame(width: 330)

            VStack(alignment: .leading, spacing: 6) {
                RangeRow(
                    label: model.t("finish.bgm.volume"),
                    value: Binding(get: { model.settingsStore.settings.bgmVolumeDB }, set: { model.settingsStore.settings.bgmVolumeDB = $0 }),
                    range: -40...(-6),
                    step: 1,
                    display: { "\(Int($0)) dB" }
                )
                Toggle(model.t("finish.bgm.ducking"), isOn: Binding(get: { model.settingsStore.settings.bgmDucking }, set: { model.settingsStore.settings.bgmDucking = $0 }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text2)
                Hint(text: model.t("finish.bgm.note"), size: 8.5)
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel(text: model.t("sfx.title"))
                HStack(spacing: 6) {
                    Picker("", selection: Binding(
                        get: { model.project?.sfx?.style ?? .none },
                        set: { model.setSFXStyle($0) }
                    )) {
                        ForEach(SFXStyle.allCases) { style in
                            Text(model.t(style.localizationKey)).tag(style)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 96)
                    .help(model.t((model.project?.sfx?.style ?? .none).detailKey))
                    AppButton(title: model.t("sfx.custom.choose"), systemName: "waveform", kind: .ghost, compact: true) {
                        pickSFX()
                    }
                    .help(model.t("sfx.note"))
                    if let path = model.project?.sfx?.customPath, !path.isEmpty {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button {
                            model.setSFXCustomPath(nil)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8))
                                .foregroundStyle(Theme.text3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    RangeRow(
                        label: model.t("sfx.volume"),
                        value: Binding(get: { model.project?.sfx?.volumeDB ?? -18 }, set: { model.setSFXVolume($0) }),
                        range: -40...(-6),
                        step: 1,
                        display: { "\(Int($0)) dB" }
                    )
                    RangeRow(
                        label: model.t("sfx.intensity"),
                        value: Binding(get: { model.project?.sfx?.intensity ?? 0.6 }, set: { model.setSFXIntensity($0) }),
                        range: 0.1...1.0,
                        step: 0.05,
                        display: { String(format: "%.0f%%", $0 * 100) }
                    )
                }
                Toggle(model.t("sfx.beatSnap"), isOn: Binding(
                    get: { model.project?.sfx?.beatSnap ?? false },
                    set: { model.setBeatSnap($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 10))
                .foregroundStyle(Theme.text2)
                Hint(text: model.t("sfx.beatSnap.note"), size: 8.5)
            }
            .frame(width: 300, alignment: .leading)
        }
    }

    private var ioPanel: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 14) {
                ioCard(title: model.t("finish.io.intro"), asset: model.project?.intro) {
                    pickIntroOutro(isIntro: true)
                }
                ioCard(title: model.t("finish.io.outro"), asset: model.project?.outro) {
                    pickIntroOutro(isIntro: false)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: model.t("finish.io.length"))
                    Toggle(model.t("finish.io.enabled"), isOn: Binding(get: { model.settingsStore.settings.useIntroOutro }, set: { model.settingsStore.settings.useIntroOutro = $0 }))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                    Hint(text: model.t("finish.io.note"), size: 8.5)
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Export extras and the gadgetcut_plan description-point opt-ins live together in
    /// their own tab: both only affect the files generated alongside the video.
    private var exportPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    SectionLabel(text: model.t("finish.io.extras"))
                    Toggle(model.t("finish.io.srt"), isOn: Binding(get: { model.settingsStore.settings.exportSRT }, set: { model.settingsStore.settings.exportSRT = $0 }))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                    Toggle(model.t("finish.io.description"), isOn: Binding(get: { model.settingsStore.settings.exportDescription }, set: { model.settingsStore.settings.exportDescription = $0 }))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                    Toggle(model.t("finish.io.thumbnail"), isOn: Binding(get: { model.settingsStore.settings.exportThumbnail }, set: { model.settingsStore.settings.exportThumbnail = $0 }))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                    AppButton(title: model.t("finish.io.thumbnailStudio"), systemName: "photo.on.rectangle.angled", compact: true) {
                        showThumbnailStudio = true
                    }
                    Hint(text: model.t("finish.io.extras.note"), size: 8.5)
                        .help(model.t("export.aspect.output")
                            .replacingOccurrences(of: "{path}", with: exportFolderDisplay))
                    Spacer()
                }
                if let project = model.project,
                   let points = project.descriptionPoints,
                   !points.isEmpty {
                    gadgetcutDescriptionSection(points)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// gadgetcut_plan description points are reference-only: the user opts each
    /// point into the export description draft explicitly.
    private func gadgetcutDescriptionSection(_ points: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SectionLabel(text: model.t("finish.gadgetcut_plan.description.title"))
                Badge(text: model.t("finish.gadgetcut_plan.badge"), color: Theme.accent)
                Spacer()
            }
            Hint(text: model.t("finish.gadgetcut_plan.description.hint"), size: 8.5)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                Toggle(isOn: Binding(
                    get: { model.isGadgetcutDescriptionPointSelected(at: index) },
                    set: { enabled in
                        if enabled {
                            model.applyGadgetcutDescriptionPoint(at: index)
                        } else {
                            model.removeGadgetcutDescriptionPoint(at: index)
                        }
                    }
                )) {
                    Text(point)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.checkbox)
            }
        }
        .padding(10)
        .frame(maxWidth: 860, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.accent.opacity(0.4), lineWidth: 1))
    }

    private func ioCard(title: String, asset: MediaAsset?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: title)
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.elevated)
                    if let asset, let image = asset.kind == .video
                        ? model.mediaLibrary.videoThumbnail(for: asset)
                        : model.mediaLibrary.image(for: asset) {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "film").font(.system(size: 14)).foregroundStyle(Theme.text3)
                    }
                }
                .frame(width: 52, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.map { URL(fileURLWithPath: $0.localPath ?? $0.displayName).lastPathComponent } ?? model.t("finish.io.none"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.text2)
                        .lineLimit(1)
                    Text(model.t("finish.io.format"))
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.text3)
                }
                Spacer()
            }
            AppButton(title: model.t("finish.io.choose"), systemName: "folder", compact: true, action: action)
        }
        .padding(8)
        .frame(width: 260)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
    }

    // MARK: File pickers

    private func pickBGM() {
        let panel = NSOpenPanel()
        panel.title = model.t("finish.bgm.choose")
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            bgmDraft = BGMDraft(path: url.path, isNew: true)
        }
    }

    private func saveBGMDraft(_ draft: BGMDraft, title: String, creator: String, license: String) {
        let trimmed = { (value: String) in value.trimmingCharacters(in: .whitespacesAndNewlines) }
        model.setBGM(BGMRef(
            path: draft.path,
            title: trimmed(title).isEmpty ? nil : trimmed(title),
            creator: trimmed(creator).isEmpty ? nil : trimmed(creator),
            license: trimmed(license).isEmpty ? nil : trimmed(license)
        ))
        bgmDraft = nil
    }

    private func attributionLine(_ bgm: BGMRef) -> String {
        let parts = [bgm.title, bgm.creator, bgm.license]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    private func pickSFX() {
        let panel = NSOpenPanel()
        panel.title = model.t("sfx.custom.choose")
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.setSFXCustomPath(url.path)
        }
    }

    private func pickIntroOutro(isIntro: Bool) {
        let panel = NSOpenPanel()
        panel.title = isIntro ? model.t("finish.io.intro") : model.t("finish.io.outro")
        panel.allowedContentTypes = [.movie, .image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setIntroOutro(MediaAsset.fromFile(url), isIntro: isIntro)
    }
}

// MARK: - BGM attribution

/// A BGM file whose attribution is being entered. `isNew` is true right after
/// the user picks a file, so the sheet can be skipped. Imported catalog tracks
/// never reach this sheet: their metadata arrives with the search result.
struct BGMDraft: Identifiable {
    let path: String
    let isNew: Bool
    var title: String = ""
    var creator: String = ""
    var license: String = ""

    var id: String { path + (isNew ? "-new" : "") }
}

/// Three text fields for the credit line that goes into the video description.
/// Every field is optional: the sheet can be skipped and reopened from the
/// info button on the BGM panel.
struct BGMAttributionSheet: View {
    @EnvironmentObject private var model: AppModel
    let fileName: String
    @State private var title: String
    @State private var creator: String
    @State private var license: String
    let allowsSkip: Bool
    let onSave: (String, String, String) -> Void
    let onSkip: () -> Void
    let onCancel: () -> Void

    init(
        fileName: String,
        title: String,
        creator: String,
        license: String,
        allowsSkip: Bool,
        onSave: @escaping (String, String, String) -> Void,
        onSkip: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.fileName = fileName
        _title = State(initialValue: title)
        _creator = State(initialValue: creator)
        _license = State(initialValue: license)
        self.allowsSkip = allowsSkip
        self.onSave = onSave
        self.onSkip = onSkip
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.t(allowsSkip ? "finish.bgm.meta.addTitle" : "finish.bgm.meta.editTitle"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(fileName)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            field(model.t("finish.bgm.meta.titleField"), text: $title, placeholder: "finish.bgm.meta.placeholderTitle")
            field(model.t("finish.bgm.meta.creatorField"), text: $creator, placeholder: "finish.bgm.meta.placeholderCreator")
            field(model.t("finish.bgm.meta.licenseField"), text: $license, placeholder: "finish.bgm.meta.placeholderLicense")

            Hint(text: model.t("finish.bgm.meta.note"), size: 8.5)

            HStack(spacing: 8) {
                if allowsSkip {
                    AppButton(title: model.t("finish.bgm.meta.skip"), kind: .ghost) {
                        onSkip()
                    }
                }
                Spacer()
                AppButton(title: model.t("common.cancel"), kind: .ghost) {
                    onCancel()
                }
                AppButton(title: model.t("common.save"), kind: .primary) {
                    onSave(title, creator, license)
                }
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(Theme.bg)
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: label)
            TextField(model.t(placeholder), text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }
    }
}
