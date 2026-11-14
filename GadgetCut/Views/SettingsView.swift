import AppKit
import SwiftUI

// MARK: - SettingsView

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    @State private var tab: SettingsTab = .general
    @State private var apiKeyDraft = ""
    @State private var llmStatus: ConnectionStatus = .idle
    @State private var isFetchingModels = false
    @State private var modelFetchMessage: String?
    @State private var modelFetchFailed = false
    @State private var voiceStatus: ConnectionStatus = .idle
    @StateObject private var voiceRecorder = VoiceReferenceRecorder()
    @State private var refScript = ""
    @State private var loadedScriptPath: String?
    @State private var recordingError: AppError?
    @State private var confirmReplaceReference = false
    @State private var newPronunciationSource = ""
    @State private var newPronunciationSpoken = ""
    @State private var newPronunciationExample = ""
    @State private var dictionaryNotice: String?
    @State private var voicePreview: NSSound?
    @State private var confirmReset = false

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general, script, voice, output, about
        var id: String { rawValue }
        var titleKey: String { "settings.tab.\(rawValue)" }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .script: return "text.bubble"
            case .voice: return "waveform"
            case .output: return "folder"
            case .about: return "info.circle"
            }
        }
    }

    private enum ConnectionStatus: Equatable {
        case idle
        case testing
        case ok(String)
        case failed(String)
    }

    var body: some View {
        TabView(selection: $tab) {
            generalTab
                .tabItem { Label(model.t("settings.tab.general"), systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.general)
            scriptTab
                .tabItem { Label(model.t("settings.tab.script"), systemImage: "text.bubble") }
                .tag(SettingsTab.script)
            voiceTab
                .tabItem { Label(model.t("settings.tab.voice"), systemImage: "waveform") }
                .tag(SettingsTab.voice)
            outputTab
                .tabItem { Label(model.t("settings.tab.output"), systemImage: "folder") }
                .tag(SettingsTab.output)
            aboutTab
                .tabItem { Label(model.t("settings.tab.about"), systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .padding(14)
        .onAppear {
            apiKeyDraft = model.settingsStore.apiKey
            loadReferenceScript()
        }
        .onChange(of: model.settingsStore.settings.voiceRefTextPath) { _, _ in
            loadReferenceScript()
        }
        .confirmationDialog(model.t("settings.voice.recordReplace"), isPresented: $confirmReplaceReference) {
            Button(model.t("settings.voice.recordReplaceAction"), role: .destructive) {
                startReferenceRecording()
            }
            Button(model.t("common.cancel"), role: .cancel) {}
        } message: {
            Text(model.t("settings.voice.recordReplaceHint"))
        }
        .confirmationDialog(model.t("settings.reset.confirm"), isPresented: $confirmReset) {
            Button(model.t("settings.reset.action"), role: .destructive) {
                model.settingsStore.settings = AppSettings()
                apiKeyDraft = ""
                model.settingsStore.saveAPIKey("")
                llmStatus = .idle
                voiceStatus = .idle
            }
            Button(model.t("common.cancel"), role: .cancel) {}
        }
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Section {
                Picker(model.t("settings.language"), selection: binding(\.language)) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(model.t("settings.general.appearance"))
            } footer: {
                Text(model.t("settings.language.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField(model.t("settings.channel.placeholder"), text: binding(\.channelName))
                    .textFieldStyle(.roundedBorder)
            } header: {
                Text(model.t("settings.channel.title"))
            } footer: {
                Text(model.t("settings.channel.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.general.import")) {
                Toggle(model.t("settings.autoDownload"), isOn: binding(\.autoDownloadMedia))
                Toggle(model.t("settings.includeVideo"), isOn: binding(\.includeProductVideo))
                Toggle(model.t("settings.skipLowRes"), isOn: binding(\.skipLowResolution))
                Text(model.t("settings.import.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.general.canvas")) {
                Picker(model.t("settings.preset"), selection: binding(\.stylePresetID)) {
                    ForEach(StylePreset.all) { preset in
                        Text(model.t(preset.nameKey)).tag(preset.id)
                    }
                }
                Slider(
                    value: Binding(
                        get: { model.settingsStore.settings.safeZoneInset },
                        set: { model.settingsStore.settings.safeZoneInset = $0 }
                    ),
                    in: 0.02...0.12,
                    step: 0.01
                ) {
                    Text(model.t("settings.safeZone"))
                } minimumValueLabel: {
                    Text("2%").font(.caption2)
                } maximumValueLabel: {
                    Text("12%").font(.caption2)
                }
                Toggle(model.t("settings.introOutro"), isOn: binding(\.useIntroOutro))
            }

            Section {
                Button(model.t("settings.reset.title"), role: .destructive) {
                    confirmReset = true
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Script / LLM

    private var scriptTab: some View {
        Form {
            Section(model.t("settings.llm.provider")) {
                TextField(model.t("settings.llm.baseURL"), text: binding(\.llmBaseURL), prompt: Text("https://api.example.com/v1"))
                HStack(spacing: 6) {
                    TextField(model.t("settings.llm.model"), text: binding(\.llmModel), prompt: Text("glm-5.3-flash"))
                    Button {
                        Task { await fetchModels() }
                    } label: {
                        Label(model.t("settings.llm.fetchModels"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isFetchingModels || model.settingsStore.settings.llmBaseURL.isEmpty)
                    if isFetchingModels {
                        ProgressView().controlSize(.small)
                    }
                }
                if !model.settingsStore.settings.llmAvailableModels.isEmpty {
                    Picker(model.t("settings.llm.modelPicker"), selection: binding(\.llmModel)) {
                        ForEach(modelOptions, id: \.self) { id in
                            Text(id).tag(id)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if let modelFetchMessage {
                    Text(modelFetchMessage)
                        .font(.caption)
                        .foregroundStyle(modelFetchFailed ? .red : .secondary)
                }
                Text(model.t("settings.llm.modelsHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Slider(
                        value: Binding(
                            get: { model.settingsStore.settings.llmTemperature },
                            set: { model.settingsStore.settings.llmTemperature = $0 }
                        ),
                        in: 0...1.2,
                        step: 0.05
                    ) {
                        Text(model.t("settings.llm.temperature"))
                    }
                    Text(String(format: "%.2f", model.settingsStore.settings.llmTemperature))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                Text(model.t("settings.llm.lowTemp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.llm.key")) {
                SecureField(model.t("settings.llm.keyPlaceholder"), text: $apiKeyDraft)
                    .textContentType(.password)
                HStack {
                    Button(model.t("settings.llm.saveKey")) {
                        model.settingsStore.saveAPIKey(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines))
                        llmStatus = .ok(model.t("settings.llm.keySaved"))
                    }
                    Button(model.t("settings.llm.test")) {
                        Task { await testLLM() }
                    }
                    .disabled(llmStatus == .testing || apiKeyDraft.isEmpty)
                    statusView(llmStatus)
                    Spacer()
                }
                Text(model.t("settings.llm.keyHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.llm.notes")) {
                Label(model.t("settings.llm.note1"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(model.t("settings.llm.note2"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(model.t("settings.llm.note3"), systemImage: "info.circle")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Voice / TTS

    private var voiceTab: some View {
        let configuration = model.voiceConfiguration
        let report = TTSService().setupReport(configuration: configuration)
        let engine = configuration.engine
        return Form {
            Section(model.t("settings.voice.engine")) {
                Picker(model.t("settings.voice.engineLabel"), selection: binding(\.ttsEngine)) {
                    ForEach(TTSEngine.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Text(model.t("settings.voice.engineHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.voice.model")) {
                pathRow(
                    title: engine == .voxcpm2
                        ? model.t("settings.voice.vox.modelPath")
                        : model.t("settings.voice.modelPath"),
                    path: engine == .voxcpm2 ? binding(\.ttsVoxModelPath) : binding(\.ttsModelPath),
                    chooseDirectory: true,
                    exists: report.resolvedModelPath != nil
                )
                if let resolved = report.resolvedModelPath, report.usesFallbackModel {
                    Label(
                        (engine == .voxcpm2 && model.settingsStore.settings.ttsVoxModelPath.isEmpty
                            ? model.t("settings.voice.autoResolved")
                            : model.t("settings.voice.modelFallback")
                        ).replacingOccurrences(of: "{path}", with: resolved),
                        systemImage: "arrow.triangle.branch"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                } else if report.resolvedModelPath == nil {
                    Label(model.t("settings.voice.modelMissing"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                pathRow(
                    title: model.t("settings.voice.venvPath"),
                    path: binding(\.ttsVenvPath),
                    chooseDirectory: true,
                    exists: report.pythonPath != nil
                )
                Text(model.t(engine == .voxcpm2
                    ? "settings.voice.vox.modelHint"
                    : "settings.voice.modelHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            engineOptions(engine)

            Section(model.t("settings.voice.record")) {
                Text(model.t("settings.voice.recordHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.t("settings.voice.recordScriptLabel"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $refScript)
                    .font(.system(size: 12))
                    .frame(minHeight: 64, maxHeight: 96)
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                HStack {
                    Text(
                        model.t("settings.voice.recordScriptCount")
                            .replacingOccurrences(of: "{count}", with: "\(refScript.count)")
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.t("settings.voice.recordGuide"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button {
                        if voiceRecorder.isRecording {
                            voiceRecorder.stop()
                        } else if referenceExists {
                            confirmReplaceReference = true
                        } else {
                            startReferenceRecording()
                        }
                    } label: {
                        Label(
                            voiceRecorder.isRecording
                                ? model.t("settings.voice.recordStop")
                                : model.t("settings.voice.recordStart"),
                            systemImage: voiceRecorder.isRecording ? "stop.circle.fill" : "record.circle"
                        )
                    }
                    .disabled(refScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if voiceRecorder.isRecording {
                        Circle()
                            .fill(.red)
                            .frame(width: 6, height: 6)
                        Text(voiceRecorder.elapsedText)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.red)
                        ProgressView(value: voiceRecorder.level)
                            .frame(width: 80)
                    }

                    Button {
                        voiceRecorder.play(url: referenceURL)
                    } label: {
                        Label(model.t("settings.voice.recordPlay"), systemImage: "play.circle")
                    }
                    .disabled(!referenceExists || voiceRecorder.isRecording)

                    Button {
                        testVoice(referenceScript: refScript)
                    } label: {
                        Label(model.t("settings.voice.recordPreview"), systemImage: "speaker.wave.2")
                    }
                    .disabled(!referenceExists || voiceRecorder.isRecording || voiceRecorder.isPlaying || voiceStatus == .testing)
                    .help(model.t("settings.voice.recordPreviewHint"))

                    if voiceRecorder.isPlaying {
                        Text(model.t("settings.voice.recordPlaying"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                statusView(voiceStatus)
                if let last = voiceRecorder.lastRecording {
                    Label(
                        model.t("settings.voice.recordSaved")
                            .replacingOccurrences(of: "{seconds}", with: String(format: "%.1f", last.duration)),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)
                } else if let duration = referenceDuration {
                    Label(
                        model.t("settings.voice.recordCurrent")
                            .replacingOccurrences(of: "{seconds}", with: String(format: "%.1f", duration)),
                        systemImage: "waveform"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(model.t("settings.voice.recordEmpty"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let error = recordingError ?? voiceRecorder.lastError {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(model.localizedError(error), systemImage: "xmark.octagon.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                        if voiceRecorder.permissionDenied,
                           let settingsURL = VoiceReferenceRecorder.microphoneSettingsURL() {
                            Button(model.t("settings.voice.openMicSettings")) {
                                NSWorkspace.shared.open(settingsURL)
                            }
                            .font(.caption)
                        }
                    }
                }
            }

            Section(model.t("settings.voice.ref")) {
                pathRow(
                    title: model.t("settings.voice.refAudio"),
                    path: binding(\.voiceRefPath),
                    chooseDirectory: false,
                    exists: report.refAudioExists
                )
                pathRow(
                    title: model.t("settings.voice.refText"),
                    path: binding(\.voiceRefTextPath),
                    chooseDirectory: false,
                    exists: report.refTextExists
                )
                Text(model.t("settings.voice.refHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.voice.speech")) {
                Toggle(model.t("settings.voice.fallback"), isOn: binding(\.ttsFallbackEnabled))
                HStack {
                    Slider(
                        value: Binding(
                            get: { model.settingsStore.settings.ttsSpeed },
                            set: { model.settingsStore.settings.ttsSpeed = $0 }
                        ),
                        in: 0.8...1.2,
                        step: 0.05
                    ) {
                        Text(model.t("settings.voice.speed"))
                    }
                    Text(String(format: "%.2f×", model.settingsStore.settings.ttsSpeed))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Text(model.t("settings.voice.speedHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.t("settings.voice.rtfTarget"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(model.t("settings.voice.normalization"), isOn: binding(\.ttsNormalizationEnabled))
                HStack(spacing: 8) {
                    Text(model.t("settings.voice.dictionarySource"))
                        .frame(width: 95, alignment: .leading)
                    Spacer().frame(width: 10)
                    Text(model.t("settings.voice.dictionarySpoken"))
                    Spacer()
                    Text(model.t("settings.voice.dictionaryExample"))
                        .frame(width: 130, alignment: .leading)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                ForEach(
                    Array(model.settingsStore.settings.pronunciationEntries.enumerated()),
                    id: \.offset
                ) { index, entry in
                    HStack(spacing: 8) {
                        TextField("", text: pronunciationBinding(index: index, keyPath: \.source))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 95)
                        Image(systemName: "arrow.right")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("", text: pronunciationBinding(index: index, keyPath: \.spoken))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        TextField("", text: pronunciationBinding(index: index, keyPath: \.example))
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 130)
                        Button {
                            removePronunciation(entry)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                        .help(model.t("settings.voice.dictionaryDelete"))
                    }
                }
                if model.settingsStore.settings.pronunciationEntries.isEmpty {
                    Text(model.t("settings.voice.dictionaryEmpty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 5) {
                    TextField(
                        model.t("settings.voice.dictionarySource"),
                        text: $newPronunciationSource,
                        prompt: Text(model.t("settings.voice.dictionarySourcePrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField(
                        model.t("settings.voice.dictionarySpoken"),
                        text: $newPronunciationSpoken,
                        prompt: Text(model.t("settings.voice.dictionarySpokenPrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    TextField(
                        model.t("settings.voice.dictionaryExample"),
                        text: $newPronunciationExample,
                        prompt: Text(model.t("settings.voice.dictionaryExamplePrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    Button(model.t("settings.voice.dictionaryAdd")) {
                        addPronunciation()
                    }
                    .disabled(
                        newPronunciationSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || newPronunciationSpoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
                if let dictionaryNotice {
                    Text(dictionaryNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(model.t("settings.voice.dictionary"))
            } footer: {
                Text(model.t("settings.voice.dictionaryHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Engine options

    @ViewBuilder
    private func engineOptions(_ engine: TTSEngine) -> some View {
        switch engine {
        case .qwen:
            qwenOptionsSection
        case .voxcpm2:
            voxOptionsSection
        }
    }

    private var qwenOptionsSection: some View {
        Section {
            Picker(model.t("settings.voice.qwen.language"), selection: binding(\.qwenLanguage)) {
                Text(model.t("settings.voice.qwen.language.app")).tag("app")
                Text(model.t("settings.voice.qwen.language.auto")).tag("auto")
                Text(model.t("settings.voice.qwen.language.korean")).tag("korean")
                Text(model.t("settings.voice.qwen.language.english")).tag("english")
            }
            sliderRow(
                title: model.t("settings.voice.qwen.temperature"),
                value: binding(\.qwenTemperature),
                range: 0.10...1.20,
                step: 0.05,
                format: "%.2f"
            )
            sliderRow(
                title: model.t("settings.voice.qwen.topP"),
                value: binding(\.qwenTopP),
                range: 0.50...1.00,
                step: 0.01,
                format: "%.2f"
            )
            sliderRow(
                title: model.t("settings.voice.qwen.repetition"),
                value: binding(\.qwenRepetitionPenalty),
                range: 1.0...2.0,
                step: 0.05,
                format: "%.2f"
            )
            Stepper(
                value: binding(\.qwenTopK),
                in: 0...200,
                step: 10
            ) {
                HStack {
                    Text(model.t("settings.voice.qwen.topK"))
                    Spacer()
                    Text(model.settingsStore.settings.qwenTopK == 0
                        ? model.t("settings.voice.auto")
                        : "\(model.settingsStore.settings.qwenTopK)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Stepper(
                value: binding(\.qwenMaxTokens),
                in: 0...4096,
                step: 128
            ) {
                HStack {
                    Text(model.t("settings.voice.qwen.maxTokens"))
                    Spacer()
                    Text(model.settingsStore.settings.qwenMaxTokens == 0
                        ? model.t("settings.voice.auto")
                        : "\(model.settingsStore.settings.qwenMaxTokens)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(model.t("settings.voice.qwen.options"))
        } footer: {
            Text(model.t("settings.voice.qwen.optionsHint"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var voxOptionsSection: some View {
        Section {
            Picker(model.t("settings.voice.vox.steps"), selection: binding(\.voxInferenceSteps)) {
                ForEach([8, 10, 12, 16, 20, 24], id: \.self) { steps in
                    Text("\(steps)").tag(steps)
                }
            }
            sliderRow(
                title: model.t("settings.voice.vox.cfg"),
                value: binding(\.voxCFG),
                range: 2.0...4.0,
                step: 0.1,
                format: "%.1f"
            )
            Stepper(value: binding(\.voxWarmupPatches), in: 0...4) {
                HStack {
                    Text(model.t("settings.voice.vox.warmup"))
                    Spacer()
                    Text(model.settingsStore.settings.voxWarmupPatches == 0
                        ? model.t("settings.voice.off")
                        : "\(model.settingsStore.settings.voxWarmupPatches)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Stepper(value: binding(\.voxMaxTokens), in: 0...4096, step: 128) {
                HStack {
                    Text(model.t("settings.voice.vox.maxTokens"))
                    Spacer()
                    Text(model.settingsStore.settings.voxMaxTokens == 0
                        ? model.t("settings.voice.auto")
                        : "\(model.settingsStore.settings.voxMaxTokens)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Toggle(model.t("settings.voice.vox.design"), isOn: binding(\.voxVoiceDesignEnabled))
            if model.settingsStore.settings.voxVoiceDesignEnabled {
                TextField(
                    model.t("settings.voice.vox.designPrompt"),
                    text: binding(\.voxVoiceDesign),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
                Text(model.t("settings.voice.vox.designHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(model.t("settings.voice.vox.options"))
        } footer: {
            Text(model.t("settings.voice.vox.optionsHint"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {
        HStack {
            Slider(value: value, in: range, step: step) {
                Text(title)
            }
            Text(String(format: format, value.wrappedValue))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    // MARK: Output

    private var outputTab: some View {
        Form {
            Section(model.t("settings.output.folder")) {
                HStack {
                    TextField(model.t("settings.output.folder"), text: binding(\.outputFolder))
                        .textFieldStyle(.roundedBorder)
                    Button(model.t("common.choose")) {
                        chooseFolder(into: \.outputFolder)
                    }
                    Button {
                        NSWorkspace.shared.open(URL(fileURLWithPath: model.settingsStore.settings.outputFolder))
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .help(model.t("settings.output.reveal"))
                }
                Text(model.t("settings.output.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.output.bgm")) {
                Toggle(model.t("settings.output.ducking"), isOn: binding(\.bgmDucking))
                HStack {
                    Slider(
                        value: Binding(
                            get: { model.settingsStore.settings.bgmVolumeDB },
                            set: { model.settingsStore.settings.bgmVolumeDB = $0 }
                        ),
                        in: -40 ... -6,
                        step: 1
                    ) {
                        Text(model.t("settings.output.bgmLevel"))
                    }
                    Text("\(Int(model.settingsStore.settings.bgmVolumeDB)) dB")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)
                }
                Text(model.t("settings.output.bgmHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.output.export")) {
                LabeledContent(model.t("settings.output.aspects"), value: "16:9 · 9:16")
                LabeledContent(model.t("settings.output.fps"), value: "30 fps")
                LabeledContent(model.t("settings.output.codec"), value: "H.264 High · AAC 192 kbps")
                LabeledContent(model.t("settings.output.loudness"), value: "−14 LUFS")
                Text(model.t("settings.output.exportHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: About

    private var aboutTab: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            AppLogo(size: 56)
            Text("GadgetCut")
                .font(.system(size: 20, weight: .semibold))
            Text(model.t("settings.about.tagline"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("v\(Bundle.main.shortVersion) · build \(Bundle.main.buildNumber)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)

            Divider().frame(width: 320)

            VStack(spacing: 5) {
                LabeledContent("Bundle ID", value: "com.borasarang.GadgetCut")
                LabeledContent(model.t("settings.about.platform"), value: "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                LabeledContent(model.t("settings.about.license"), value: "MIT")
                LabeledContent(model.t("settings.about.distribution"), value: model.t("settings.about.directOnly"))
            }
            .frame(width: 380)

            HStack(spacing: 8) {
                Button(model.t("settings.about.openLogs")) {
                    NSWorkspace.shared.activateFileViewerSelecting([DebugLogger.logFileURL])
                }
                Button(model.t("toolbar.debug")) {
                    openWindow(id: "debug")
                }
            }
            .padding(.top, 2)

            Text(model.t("settings.about.note"))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    // MARK: Controls

    private func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settingsStore.settings[keyPath: keyPath] },
            set: { model.settingsStore.settings[keyPath: keyPath] = $0 }
        )
    }

    private func pronunciationBinding(
        index: Int,
        keyPath: WritableKeyPath<PronunciationEntry, String>
    ) -> Binding<String> {
        Binding(
            get: {
                guard model.settingsStore.settings.pronunciationEntries.indices.contains(index) else { return "" }
                return model.settingsStore.settings.pronunciationEntries[index][keyPath: keyPath]
            },
            set: { value in
                guard model.settingsStore.settings.pronunciationEntries.indices.contains(index) else { return }
                model.settingsStore.settings.pronunciationEntries[index][keyPath: keyPath] = value
            }
        )
    }

    private var referenceURL: URL {
        URL(fileURLWithPath: model.settingsStore.settings.voiceRefPath)
    }

    private var referenceExists: Bool {
        FileManager.default.fileExists(atPath: referenceURL.path)
    }

    private var referenceDuration: Double? {
        guard referenceExists else { return nil }
        return TTSService.duration(of: referenceURL)
    }

    private var modelOptions: [String] {
        var options = model.settingsStore.settings.llmAvailableModels
        let current = model.settingsStore.settings.llmModel
        if !current.isEmpty, !options.contains(current) {
            options.insert(current, at: 0)
        }
        return options
    }

    private func pathRow(title: String, path: Binding<String>, chooseDirectory: Bool, exists: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Label(
                    exists ? model.t("settings.voice.present") : model.t("settings.voice.absent"),
                    systemImage: exists ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(exists ? .green : .orange)
            }
            HStack(spacing: 6) {
                TextField(title, text: path)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10, design: .monospaced))
                Button(model.t("common.choose")) {
                    if chooseDirectory {
                        chooseFolder(into: nil, direct: path)
                    } else {
                        chooseFile(into: path)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func statusView(_ status: ConnectionStatus) -> some View {
        switch status {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 5) {
                ProgressView().controlSize(.small)
                Text(model.t("settings.test.testing")).font(.caption).foregroundStyle(.secondary)
            }
        case .ok(let text):
            Label(text, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
                .lineLimit(1)
        case .failed(let text):
            Label(text, systemImage: "xmark.octagon.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    // MARK: Pickers

    private func chooseFolder(into keyPath: WritableKeyPath<AppSettings, String>?, direct: Binding<String>? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            if let keyPath {
                model.settingsStore.settings[keyPath: keyPath] = url.path
            } else {
                direct?.wrappedValue = url.path
            }
        }
    }

    private func chooseFile(into path: Binding<String>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            path.wrappedValue = url.path
        }
    }

    // MARK: Tests

    private func testLLM() async {
        llmStatus = .testing
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        model.settingsStore.saveAPIKey(key)
        do {
            guard let base = LLMModelCatalog.modelsURL(baseURL: model.settingsStore.settings.llmBaseURL) else {
                llmStatus = .failed(model.t("error.net.badURL"))
                return
            }
            var request = URLRequest(url: base)
            request.timeoutInterval = 15
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                llmStatus = .failed(model.t("settings.llm.test.noHTTP"))
                return
            }
            if (200..<300).contains(http.statusCode) {
                llmStatus = .ok("HTTP \(http.statusCode) · \(data.count) B")
                model.logger.info("Settings", "LLM endpoint OK · HTTP \(http.statusCode)")
            } else {
                llmStatus = .failed("HTTP \(http.statusCode)")
                model.logger.warn("Settings", "LLM endpoint HTTP \(http.statusCode)")
            }
        } catch {
            llmStatus = .failed(error.localizedDescription)
            model.logger.warn("Settings", "LLM check failed: \(error.localizedDescription)")
        }
    }

    private func fetchModels() async {
        guard !isFetchingModels else { return }
        isFetchingModels = true
        modelFetchFailed = false
        modelFetchMessage = nil
        defer { isFetchingModels = false }

        guard let url = LLMModelCatalog.modelsURL(baseURL: model.settingsStore.settings.llmBaseURL) else {
            modelFetchFailed = true
            modelFetchMessage = model.t("error.net.badURL")
            return
        }
        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = draft.isEmpty ? model.settingsStore.apiKey : draft
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "GadgetCut.LLM", code: 0, userInfo: [
                    NSLocalizedDescriptionKey: model.t("settings.llm.test.noHTTP")
                ])
            }
            guard (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "GadgetCut.LLM", code: http.statusCode, userInfo: [
                    NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"
                ])
            }
            let models = try LLMModelCatalog.parse(data)
            model.settingsStore.settings.llmAvailableModels = models
            modelFetchMessage = model.t("settings.llm.modelsLoaded")
                .replacingOccurrences(of: "{count}", with: "\(models.count)")
            model.logger.info("Settings", "LLM models fetched · \(models.count) · \(url.absoluteString)")
        } catch {
            modelFetchFailed = true
            modelFetchMessage = model.t("settings.llm.modelsFailed") + " " + error.localizedDescription
            model.logger.warn("Settings", "LLM model fetch failed: \(error.localizedDescription)")
        }
    }

    private func loadReferenceScript() {
        let path = model.settingsStore.settings.voiceRefTextPath
        guard loadedScriptPath != path else { return }
        loadedScriptPath = path
        if let text = try? String(contentsOfFile: path, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            refScript = text
        } else {
            refScript = model.t("settings.voice.recordScriptDefault")
        }
    }

    private func startReferenceRecording() {
        recordingError = nil
        voiceRecorder.clearError()
        let settings = model.settingsStore.settings
        let audioURL = URL(fileURLWithPath: settings.voiceRefPath)
        let textURL = URL(fileURLWithPath: settings.voiceRefTextPath)
        Task { @MainActor in
            do {
                try await voiceRecorder.start(
                    script: refScript,
                    audioDestination: audioURL,
                    textDestination: textURL
                )
                loadedScriptPath = settings.voiceRefTextPath
            } catch let appError as AppError {
                recordingError = appError
                model.logger.error("Settings", "\(appError.code) reference recording failed: \(appError.detail)")
            } catch {
                recordingError = AppError(.audio, 6, messageKey: "error.audio.recording", detail: error.localizedDescription)
                model.logger.error("Settings", "reference recording failed: \(error.localizedDescription)")
            }
        }
    }

    private func addPronunciation() {
        let source = newPronunciationSource.trimmingCharacters(in: .whitespacesAndNewlines)
        let spoken = newPronunciationSpoken.trimmingCharacters(in: .whitespacesAndNewlines)
        let example = newPronunciationExample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !spoken.isEmpty else { return }
        let entries = model.settingsStore.settings.pronunciationEntries
        guard !entries.contains(where: { $0.source.caseInsensitiveCompare(source) == .orderedSame }) else {
            dictionaryNotice = model.t("settings.voice.dictionaryDuplicate")
            return
        }
        model.settingsStore.settings.pronunciationEntries.append(
            PronunciationEntry(source: source, spoken: spoken, example: example)
        )
        newPronunciationSource = ""
        newPronunciationSpoken = ""
        newPronunciationExample = ""
        dictionaryNotice = model.t("settings.voice.dictionaryAdded")
            .replacingOccurrences(of: "{source}", with: source)
            .replacingOccurrences(of: "{spoken}", with: spoken)
        model.logger.info("Settings", "pronunciation entry added · \(source) → \(spoken)")
    }

    private func removePronunciation(_ entry: PronunciationEntry) {
        model.settingsStore.settings.pronunciationEntries.removeAll { $0.id == entry.id }
        dictionaryNotice = nil
        model.logger.info("Settings", "pronunciation entry removed · \(entry.source)")
    }

    private func testVoice(referenceScript: String? = nil) {
        guard voiceStatus != .testing else { return }
        voiceStatus = .testing
        let settings = model.settingsStore.settings
        let language = model.settingsStore.language
        let script = referenceScript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sentence = script.isEmpty
            ? L10n.string("settings.voice.testSentence", language: language)
            : script
        Task { @MainActor in
            let configuration = TTSService.configuration(settings: settings, language: language)
            let service = TTSService()
            let started = Date()
            do {
                let result = try await service.synthesize(text: sentence, configuration: configuration)
                await service.shutdown()
                let engine = result.usedFallback ? "macOS say" : result.engine.displayName
                let wall = Date().timeIntervalSince(started)
                voiceStatus = .ok(String(
                    format: "%@ · %.1fs audio · %.1fs wall",
                    engine, result.duration, wall
                ))
                voicePreview?.stop()
                if let sound = NSSound(contentsOf: result.url, byReference: true) {
                    voicePreview = sound
                    sound.play()
                }
                model.logger.info(
                    "Settings",
                    String(format: "voice test %@ · %.1fs audio · %.1fs wall · fallback=%@",
                           engine, result.duration, wall, result.usedFallback ? "yes" : "no")
                )
            } catch {
                await service.shutdown()
                if let appError = error as? AppError {
                    voiceStatus = .failed(model.localizedError(appError))
                } else {
                    voiceStatus = .failed(error.localizedDescription)
                }
                model.logger.warn("Settings", "voice test failed: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Bundle helpers

extension Bundle {
    var buildNumber: String {
        (infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }
}
