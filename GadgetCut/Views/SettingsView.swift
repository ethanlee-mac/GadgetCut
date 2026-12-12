import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - SettingsView

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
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
    @State private var pendingSample: PendingVoiceSample?
    @State private var importScript = ""
    @State private var importError: AppError?
    @State private var importNotice: String?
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
                .tabItem { Label(app.t("settings.tab.general"), systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.general)
            scriptTab
                .tabItem { Label(app.t("settings.tab.script"), systemImage: "text.bubble") }
                .tag(SettingsTab.script)
            voiceTab
                .tabItem { Label(app.t("settings.tab.voice"), systemImage: "waveform") }
                .tag(SettingsTab.voice)
            outputTab
                .tabItem { Label(app.t("settings.tab.output"), systemImage: "folder") }
                .tag(SettingsTab.output)
            aboutTab
                .tabItem { Label(app.t("settings.tab.about"), systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .padding(14)
        .onAppear {
            apiKeyDraft = app.settingsStore.apiKey
            loadReferenceScript()
        }
        .onChange(of: app.settingsStore.settings.voiceRefTextPath) { _, _ in
            loadReferenceScript()
        }
        .onChange(of: app.settingsStore.settings.voiceRefPath) { _, newPath in
            // Pointing the reference at an unrelated file makes the recorded
            // provenance wrong. Keep the neutral "current reference" state.
            guard newPath != appOwnedReferenceAudioURL.path else { return }
            app.settingsStore.settings.voiceRefSource = ""
            app.settingsStore.settings.voiceRefSourceName = ""
            app.settingsStore.settings.voiceRefUpdatedAt = 0
        }
        .onChange(of: voiceRecorder.lastRecording) { _, newValue in
            guard newValue != nil else { return }
            app.settingsStore.settings.voiceRefSource = VoiceReferenceSource.recorded.rawValue
            app.settingsStore.settings.voiceRefSourceName = ""
            app.settingsStore.settings.voiceRefUpdatedAt = Date().timeIntervalSince1970
        }
        .sheet(item: $pendingSample) { sample in
            // The sheet is built from the item, not from separate state, so a
            // file picked while the open panel is still tearing down can never
            // present an empty "no file selected" sheet.
            VoiceSampleImportSheet(
                fileName: sample.url.lastPathComponent,
                sampleURL: sample.url,
                script: $importScript,
                importError: $importError,
                onCancel: {
                    pendingSample = nil
                    importError = nil
                },
                onImport: performVoiceImport
            )
        }
        .confirmationDialog(app.t("settings.voice.recordReplace"), isPresented: $confirmReplaceReference) {
            Button(app.t("settings.voice.recordReplaceAction"), role: .destructive) {
                startReferenceRecording()
            }
            Button(app.t("common.cancel"), role: .cancel) {}
        } message: {
            Text(app.t("settings.voice.recordReplaceHint"))
        }
        .confirmationDialog(app.t("settings.reset.confirm"), isPresented: $confirmReset) {
            Button(app.t("settings.reset.action"), role: .destructive) {
                app.settingsStore.settings = AppSettings()
                apiKeyDraft = ""
                app.settingsStore.saveAPIKey("")
                llmStatus = .idle
                voiceStatus = .idle
            }
            Button(app.t("common.cancel"), role: .cancel) {}
        }
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Section {
                Picker(app.t("settings.language"), selection: binding(\.language)) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(app.t("settings.general.appearance"))
            } footer: {
                Text(app.t("settings.language.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField(app.t("settings.channel.placeholder"), text: binding(\.channelName))
                    .textFieldStyle(.roundedBorder)
            } header: {
                Text(app.t("settings.channel.title"))
            } footer: {
                Text(app.t("settings.channel.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.general.import")) {
                Toggle(app.t("settings.autoDownload"), isOn: binding(\.autoDownloadMedia))
                Toggle(app.t("settings.includeVideo"), isOn: binding(\.includeProductVideo))
                Toggle(app.t("settings.skipLowRes"), isOn: binding(\.skipLowResolution))
                Text(app.t("settings.import.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.general.canvas")) {
                Picker(app.t("settings.preset"), selection: binding(\.stylePresetID)) {
                    ForEach(StylePreset.all) { preset in
                        Text(app.t(preset.nameKey)).tag(preset.id)
                    }
                }
                Slider(
                    value: Binding(
                        get: { app.settingsStore.settings.safeZoneInset },
                        set: { app.settingsStore.settings.safeZoneInset = $0 }
                    ),
                    in: 0.02...0.12,
                    step: 0.01
                ) {
                    Text(app.t("settings.safeZone"))
                } minimumValueLabel: {
                    Text("2%").font(.caption2)
                } maximumValueLabel: {
                    Text("12%").font(.caption2)
                }
                Toggle(app.t("settings.introOutro"), isOn: binding(\.useIntroOutro))
            }

            Section {
                Button(app.t("settings.reset.title"), role: .destructive) {
                    confirmReset = true
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Script / LLM

    private var scriptTab: some View {
        Form {
            Section(app.t("settings.llm.provider")) {
                TextField(app.t("settings.llm.baseURL"), text: binding(\.llmBaseURL), prompt: Text("https://api.example.com/v1"))
                HStack(spacing: 6) {
                    TextField(app.t("settings.llm.model"), text: binding(\.llmModel), prompt: Text("glm-5.3-flash"))
                    Button {
                        Task { await fetchModels() }
                    } label: {
                        Label(app.t("settings.llm.fetchModels"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isFetchingModels || app.settingsStore.settings.llmBaseURL.isEmpty)
                    if isFetchingModels {
                        ProgressView().controlSize(.small)
                    }
                }
                if !app.settingsStore.settings.llmAvailableModels.isEmpty {
                    Picker(app.t("settings.llm.modelPicker"), selection: binding(\.llmModel)) {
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
                Text(app.t("settings.llm.modelsHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Slider(
                        value: Binding(
                            get: { app.settingsStore.settings.llmTemperature },
                            set: { app.settingsStore.settings.llmTemperature = $0 }
                        ),
                        in: 0...1.2,
                        step: 0.05
                    ) {
                        Text(app.t("settings.llm.temperature"))
                    }
                    Text(String(format: "%.2f", app.settingsStore.settings.llmTemperature))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                Text(app.t("settings.llm.lowTemp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.llm.key")) {
                SecureField(app.t("settings.llm.keyPlaceholder"), text: $apiKeyDraft)
                    .textContentType(.password)
                HStack {
                    Button(app.t("settings.llm.saveKey")) {
                        app.settingsStore.saveAPIKey(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines))
                        llmStatus = .ok(app.t("settings.llm.keySaved"))
                    }
                    Button(app.t("settings.llm.test")) {
                        Task { await testLLM() }
                    }
                    .disabled(llmStatus == .testing || apiKeyDraft.isEmpty)
                    statusView(llmStatus)
                    Spacer()
                }
                Text(app.t("settings.llm.keyHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.llm.notes")) {
                Label(app.t("settings.llm.note1"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(app.t("settings.llm.note2"), systemImage: "checkmark.circle")
                    .font(.caption)
                Label(app.t("settings.llm.note3"), systemImage: "info.circle")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Voice / TTS

    private var voiceTab: some View {
        let configuration = app.voiceConfiguration
        let report = TTSService().setupReport(configuration: configuration)
        let engine = configuration.engine
        let importedReference = app.settingsStore.settings.voiceRefSource == VoiceReferenceSource.imported.rawValue
        return Form {
            Section(app.t("settings.voice.engine")) {
                Picker(app.t("settings.voice.engineLabel"), selection: binding(\.ttsEngine)) {
                    ForEach(TTSEngine.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Text(app.t("settings.voice.engineHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.voice.model")) {
                pathRow(
                    title: engine == .voxcpm2
                        ? app.t("settings.voice.vox.modelPath")
                        : app.t("settings.voice.modelPath"),
                    path: engine == .voxcpm2 ? binding(\.ttsVoxModelPath) : binding(\.ttsModelPath),
                    chooseDirectory: true,
                    exists: report.resolvedModelPath != nil
                )
                if let resolved = report.resolvedModelPath, report.usesFallbackModel {
                    Label(
                        (engine == .voxcpm2 && app.settingsStore.settings.ttsVoxModelPath.isEmpty
                            ? app.t("settings.voice.autoResolved")
                            : app.t("settings.voice.modelFallback")
                        ).replacingOccurrences(of: "{path}", with: resolved),
                        systemImage: "arrow.triangle.branch"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                } else if report.resolvedModelPath == nil {
                    Label(app.t("settings.voice.modelMissing"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                pathRow(
                    title: app.t("settings.voice.venvPath"),
                    path: binding(\.ttsVenvPath),
                    chooseDirectory: true,
                    exists: report.pythonPath != nil
                )
                Text(app.t(engine == .voxcpm2
                    ? "settings.voice.vox.modelHint"
                    : "settings.voice.modelHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            engineOptions(engine)

            Section(app.t(importedReference ? "settings.voice.sample" : "settings.voice.record")) {
                Text(app.t(importedReference ? "settings.voice.sampleHint" : "settings.voice.recordHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(app.t(importedReference ? "settings.voice.sampleScriptLabel" : "settings.voice.recordScriptLabel"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $refScript)
                    .font(.system(size: 12))
                    .frame(minHeight: 64, maxHeight: 96)
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                HStack {
                    Text(
                        app.t("settings.voice.recordScriptCount")
                            .replacingOccurrences(of: "{count}", with: "\(refScript.count)")
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Text(app.t(importedReference ? "settings.voice.sampleGuide" : "settings.voice.recordGuide"))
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
                                ? app.t("settings.voice.recordStop")
                                : app.t("settings.voice.recordStart"),
                            systemImage: voiceRecorder.isRecording ? "stop.circle.fill" : "record.circle"
                        )
                    }
                    .disabled(refScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        importNotice = nil
                        importError = nil
                        recordingError = nil
                        pickSampleFile()
                    } label: {
                        Label(app.t("settings.voice.import"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(voiceRecorder.isRecording)
                    .help(app.t("settings.voice.importHint"))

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
                        Label(
                            app.t(importedReference ? "settings.voice.importPlay" : "settings.voice.recordPlay"),
                            systemImage: "play.circle"
                        )
                    }
                    .disabled(!referenceExists || voiceRecorder.isRecording)

                    Button {
                        testVoice(referenceScript: refScript)
                    } label: {
                        Label(app.t("settings.voice.recordPreview"), systemImage: "speaker.wave.2")
                    }
                    .disabled(!referenceExists || voiceRecorder.isRecording || voiceRecorder.isPlaying || voiceStatus == .testing)
                    .help(app.t("settings.voice.recordPreviewHint"))

                    if voiceRecorder.isPlaying {
                        Text(app.t("settings.voice.recordPlaying"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                statusView(voiceStatus)
                if let last = voiceRecorder.lastRecording {
                    Label(
                        app.t("settings.voice.recordSaved")
                            .replacingOccurrences(of: "{seconds}", with: String(format: "%.1f", last.duration)),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)
                } else if let duration = referenceDuration {
                    Label(
                        referenceStatusText(duration: duration, imported: importedReference),
                        systemImage: importedReference ? "square.and.arrow.down" : "waveform"
                    )
                    .font(.caption)
                    .foregroundStyle(importedReference ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(referenceStatusText(duration: duration, imported: importedReference))
                } else {
                    Text(app.t("settings.voice.recordEmpty"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let importNotice {
                    Label(importNotice, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                if let error = recordingError ?? voiceRecorder.lastError {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 6) {
                            Label(app.localizedError(error), systemImage: "xmark.octagon.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                            Spacer(minLength: 4)
                            Button {
                                recordingError = nil
                                voiceRecorder.clearError()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help(app.t("settings.voice.errorDismiss"))
                            .accessibilityLabel(app.t("settings.voice.errorDismiss"))
                        }
                        if voiceRecorder.permissionDenied,
                           let settingsURL = VoiceReferenceRecorder.microphoneSettingsURL() {
                            Button(app.t("settings.voice.openMicSettings")) {
                                NSWorkspace.shared.open(settingsURL)
                            }
                            .font(.caption)
                        }
                    }
                }
            }

            Section(app.t("settings.voice.ref")) {
                pathRow(
                    title: app.t("settings.voice.refAudio"),
                    path: binding(\.voiceRefPath),
                    chooseDirectory: false,
                    exists: report.refAudioExists
                )
                pathRow(
                    title: app.t("settings.voice.refText"),
                    path: binding(\.voiceRefTextPath),
                    chooseDirectory: false,
                    exists: report.refTextExists
                )
                Text(app.t("settings.voice.refHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.voice.speech")) {
                Toggle(app.t("settings.voice.fallback"), isOn: binding(\.ttsFallbackEnabled))
                HStack {
                    Slider(
                        value: Binding(
                            get: { app.settingsStore.settings.ttsSpeed },
                            set: { app.settingsStore.settings.ttsSpeed = $0 }
                        ),
                        in: 0.8...1.2,
                        step: 0.05
                    ) {
                        Text(app.t("settings.voice.speed"))
                    }
                    Text(String(format: "%.2f×", app.settingsStore.settings.ttsSpeed))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Text(app.t("settings.voice.speedHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(app.t("settings.voice.rtfTarget"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(app.t("settings.voice.normalization"), isOn: binding(\.ttsNormalizationEnabled))
                HStack(spacing: 8) {
                    Text(app.t("settings.voice.dictionarySource"))
                        .frame(width: 95, alignment: .leading)
                    Spacer().frame(width: 10)
                    Text(app.t("settings.voice.dictionarySpoken"))
                    Spacer()
                    Text(app.t("settings.voice.dictionaryExample"))
                        .frame(width: 130, alignment: .leading)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                ForEach(
                    Array(app.settingsStore.settings.pronunciationEntries.enumerated()),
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
                        .help(app.t("settings.voice.dictionaryDelete"))
                    }
                }
                if app.settingsStore.settings.pronunciationEntries.isEmpty {
                    Text(app.t("settings.voice.dictionaryEmpty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 5) {
                    TextField(
                        app.t("settings.voice.dictionarySource"),
                        text: $newPronunciationSource,
                        prompt: Text(app.t("settings.voice.dictionarySourcePrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField(
                        app.t("settings.voice.dictionarySpoken"),
                        text: $newPronunciationSpoken,
                        prompt: Text(app.t("settings.voice.dictionarySpokenPrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    TextField(
                        app.t("settings.voice.dictionaryExample"),
                        text: $newPronunciationExample,
                        prompt: Text(app.t("settings.voice.dictionaryExamplePrompt"))
                    )
                    .textFieldStyle(.roundedBorder)
                    Button(app.t("settings.voice.dictionaryAdd")) {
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
                Text(app.t("settings.voice.dictionary"))
            } footer: {
                Text(app.t("settings.voice.dictionaryHint"))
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
            Picker(app.t("settings.voice.qwen.language"), selection: binding(\.qwenLanguage)) {
                Text(app.t("settings.voice.qwen.language.app")).tag("app")
                Text(app.t("settings.voice.qwen.language.auto")).tag("auto")
                Text(app.t("settings.voice.qwen.language.korean")).tag("korean")
                Text(app.t("settings.voice.qwen.language.english")).tag("english")
            }
            sliderRow(
                title: app.t("settings.voice.qwen.temperature"),
                value: binding(\.qwenTemperature),
                range: 0.10...1.20,
                step: 0.05,
                format: "%.2f"
            )
            sliderRow(
                title: app.t("settings.voice.qwen.topP"),
                value: binding(\.qwenTopP),
                range: 0.50...1.00,
                step: 0.01,
                format: "%.2f"
            )
            sliderRow(
                title: app.t("settings.voice.qwen.repetition"),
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
                    Text(app.t("settings.voice.qwen.topK"))
                    Spacer()
                    Text(app.settingsStore.settings.qwenTopK == 0
                        ? app.t("settings.voice.auto")
                        : "\(app.settingsStore.settings.qwenTopK)")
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
                    Text(app.t("settings.voice.qwen.maxTokens"))
                    Spacer()
                    Text(app.settingsStore.settings.qwenMaxTokens == 0
                        ? app.t("settings.voice.auto")
                        : "\(app.settingsStore.settings.qwenMaxTokens)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(app.t("settings.voice.qwen.options"))
        } footer: {
            Text(app.t("settings.voice.qwen.optionsHint"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var voxOptionsSection: some View {
        Section {
            Picker(app.t("settings.voice.vox.steps"), selection: binding(\.voxInferenceSteps)) {
                ForEach([8, 10, 12, 16, 20, 24], id: \.self) { steps in
                    Text("\(steps)").tag(steps)
                }
            }
            sliderRow(
                title: app.t("settings.voice.vox.cfg"),
                value: binding(\.voxCFG),
                range: 2.0...4.0,
                step: 0.1,
                format: "%.1f"
            )
            Stepper(value: binding(\.voxWarmupPatches), in: 0...4) {
                HStack {
                    Text(app.t("settings.voice.vox.warmup"))
                    Spacer()
                    Text(app.settingsStore.settings.voxWarmupPatches == 0
                        ? app.t("settings.voice.off")
                        : "\(app.settingsStore.settings.voxWarmupPatches)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Stepper(value: binding(\.voxMaxTokens), in: 0...4096, step: 128) {
                HStack {
                    Text(app.t("settings.voice.vox.maxTokens"))
                    Spacer()
                    Text(app.settingsStore.settings.voxMaxTokens == 0
                        ? app.t("settings.voice.auto")
                        : "\(app.settingsStore.settings.voxMaxTokens)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Toggle(app.t("settings.voice.vox.design"), isOn: binding(\.voxVoiceDesignEnabled))
            if app.settingsStore.settings.voxVoiceDesignEnabled {
                TextField(
                    app.t("settings.voice.vox.designPrompt"),
                    text: binding(\.voxVoiceDesign),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
                Text(app.t("settings.voice.vox.designHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(app.t("settings.voice.vox.options"))
        } footer: {
            Text(app.t("settings.voice.vox.optionsHint"))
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
            Section(app.t("settings.library.folder")) {
                HStack {
                    TextField(app.t("settings.library.folder"), text: binding(\.libraryPath))
                        .textFieldStyle(.roundedBorder)
                    Button(app.t("common.choose")) {
                        chooseFolder(into: \.libraryPath)
                    }
                    Button {
                        let url = URL(fileURLWithPath: app.settingsStore.settings.libraryPath)
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .help(app.t("settings.library.reveal"))
                }
                Text(app.t("settings.library.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.output.folder")) {
                HStack {
                    TextField(app.t("settings.output.folder"), text: binding(\.outputFolder))
                        .textFieldStyle(.roundedBorder)
                    Button(app.t("common.choose")) {
                        chooseFolder(into: \.outputFolder)
                    }
                    Button {
                        NSWorkspace.shared.open(URL(fileURLWithPath: app.settingsStore.settings.outputFolder))
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .help(app.t("settings.output.reveal"))
                }
                Text(app.t("settings.output.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.output.bgm")) {
                Toggle(app.t("settings.output.ducking"), isOn: binding(\.bgmDucking))
                HStack {
                    Slider(
                        value: Binding(
                            get: { app.settingsStore.settings.bgmVolumeDB },
                            set: { app.settingsStore.settings.bgmVolumeDB = $0 }
                        ),
                        in: -40 ... -6,
                        step: 1
                    ) {
                        Text(app.t("settings.output.bgmLevel"))
                    }
                    Text("\(Int(app.settingsStore.settings.bgmVolumeDB)) dB")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .trailing)
                }
                Text(app.t("settings.output.bgmHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(app.t("settings.output.export")) {
                LabeledContent(app.t("settings.output.aspects"), value: "16:9 · 9:16")
                LabeledContent(app.t("settings.output.fps"), value: "30 fps")
                LabeledContent(app.t("settings.output.codec"), value: "H.264 High · AAC 192 kbps")
                LabeledContent(app.t("settings.output.loudness"), value: "−14 LUFS")
                Text(app.t("settings.output.exportHint"))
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
            Text(app.t("settings.about.tagline"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("v\(Bundle.main.shortVersion) · build \(Bundle.main.buildNumber)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)

            Divider().frame(width: 320)

            VStack(spacing: 5) {
                LabeledContent("Bundle ID", value: "com.borasarang.GadgetCut")
                LabeledContent(app.t("settings.about.platform"), value: "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                LabeledContent(app.t("settings.about.license"), value: "MIT")
                LabeledContent(app.t("settings.about.distribution"), value: app.t("settings.about.directOnly"))
            }
            .frame(width: 380)

            HStack(spacing: 8) {
                Button(app.t("settings.about.openLogs")) {
                    NSWorkspace.shared.activateFileViewerSelecting([DebugLogger.logFileURL])
                }
                Button(app.t("toolbar.debug")) {
                    openWindow(id: "debug")
                }
            }
            .padding(.top, 2)

            Text(app.t("settings.about.note"))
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
            get: { app.settingsStore.settings[keyPath: keyPath] },
            set: { app.settingsStore.settings[keyPath: keyPath] = $0 }
        )
    }

    private func pronunciationBinding(
        index: Int,
        keyPath: WritableKeyPath<PronunciationEntry, String>
    ) -> Binding<String> {
        Binding(
            get: {
                guard app.settingsStore.settings.pronunciationEntries.indices.contains(index) else { return "" }
                return app.settingsStore.settings.pronunciationEntries[index][keyPath: keyPath]
            },
            set: { value in
                guard app.settingsStore.settings.pronunciationEntries.indices.contains(index) else { return }
                app.settingsStore.settings.pronunciationEntries[index][keyPath: keyPath] = value
            }
        )
    }

    private var referenceURL: URL {
        URL(fileURLWithPath: app.settingsStore.settings.voiceRefPath)
    }

    private var referenceExists: Bool {
        FileManager.default.fileExists(atPath: referenceURL.path)
    }

    private var referenceDuration: Double? {
        guard referenceExists else { return nil }
        return TTSService.duration(of: referenceURL)
    }

    /// Persistent provenance label: an imported sample keeps showing its file
    /// name, so the pane no longer looks like a recording after a restart.
    private func referenceStatusText(duration: Double, imported: Bool) -> String {
        let seconds = String(format: "%.1f", duration)
        if imported {
            let name = app.settingsStore.settings.voiceRefSourceName
            guard !name.isEmpty else {
                return app.t("settings.voice.importedBadgeNoName")
                    .replacingOccurrences(of: "{seconds}", with: seconds)
            }
            return app.t("settings.voice.importedBadge")
                .replacingOccurrences(of: "{name}", with: name)
                .replacingOccurrences(of: "{seconds}", with: seconds)
        }
        if app.settingsStore.settings.voiceRefSource == VoiceReferenceSource.recorded.rawValue {
            return app.t("settings.voice.recordedBadge")
                .replacingOccurrences(of: "{seconds}", with: seconds)
        }
        return app.t("settings.voice.recordCurrent")
            .replacingOccurrences(of: "{seconds}", with: seconds)
    }

    private var modelOptions: [String] {
        var options = app.settingsStore.settings.llmAvailableModels
        let current = app.settingsStore.settings.llmModel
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
                    exists ? app.t("settings.voice.present") : app.t("settings.voice.absent"),
                    systemImage: exists ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(exists ? .green : .orange)
            }
            HStack(spacing: 6) {
                TextField(title, text: path)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10, design: .monospaced))
                Button(app.t("common.choose")) {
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
                Text(app.t("settings.test.testing")).font(.caption).foregroundStyle(.secondary)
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
                app.settingsStore.settings[keyPath: keyPath] = url.path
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

    // MARK: Reference import

    private var appOwnedReferenceAudioURL: URL {
        URL(fileURLWithPath: NSString(
            string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav"
        ).expandingTildeInPath)
    }

    private var appOwnedReferenceTextURL: URL {
        appOwnedReferenceAudioURL.deletingLastPathComponent().appendingPathComponent("ref.txt")
    }

    private func pickSampleFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio]
        panel.message = app.t("settings.voice.importPanel")
        panel.prompt = app.t("settings.voice.import")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            recordingError = AppError(
                .audio, 11,
                messageKey: "error.audio.referenceImport",
                detail: url.path
            )
            return
        }
        importScript = ""
        // Present after the open panel has fully ended its modal session.
        // Presenting in the same run-loop turn was dropping the sheet and
        // leaving the settings window looking as if nothing was selected.
        DispatchQueue.main.async {
            pendingSample = PendingVoiceSample(url: url)
        }
    }

    private func performVoiceImport() {
        guard let sample = pendingSample else { return }
        let source = sample.url
        let script = importScript.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let duration = try VoiceReferenceImporter.importSample(
                from: source,
                audioDestination: appOwnedReferenceAudioURL,
                textDestination: appOwnedReferenceTextURL,
                script: script
            )
            app.settingsStore.settings.voiceRefPath = appOwnedReferenceAudioURL.path
            app.settingsStore.settings.voiceRefTextPath = appOwnedReferenceTextURL.path
            app.settingsStore.settings.voiceRefSource = VoiceReferenceSource.imported.rawValue
            app.settingsStore.settings.voiceRefSourceName = source.lastPathComponent
            app.settingsStore.settings.voiceRefUpdatedAt = Date().timeIntervalSince1970
            loadedScriptPath = appOwnedReferenceTextURL.path
            // Keep the editor equal to what was written to ref.txt. An empty
            // transcript is valid for cloning and must not be replaced with
            // unrelated sample text.
            refScript = script
            importNotice = app.t("settings.voice.importDone")
                .replacingOccurrences(of: "{seconds}", with: String(format: "%.1f", duration))
            importError = nil
            recordingError = nil
            voiceRecorder.clearOutcome()
            app.logger.info("Settings", "voice sample imported · \(String(format: "%.1f", duration))s")
            pendingSample = nil
        } catch let error as AppError {
            importError = error
            app.logger.warn("Settings", "voice sample import failed: \(error.detail)")
        } catch {
            importError = AppError(
                .audio, 11,
                messageKey: "error.audio.referenceImport",
                detail: error.localizedDescription
            )
        }
    }

    // MARK: Tests

    private func testLLM() async {
        llmStatus = .testing
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        app.settingsStore.saveAPIKey(key)
        do {
            guard let base = LLMModelCatalog.modelsURL(baseURL: app.settingsStore.settings.llmBaseURL) else {
                llmStatus = .failed(app.t("error.net.badURL"))
                return
            }
            var request = URLRequest(url: base)
            request.timeoutInterval = 15
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                llmStatus = .failed(app.t("settings.llm.test.noHTTP"))
                return
            }
            if (200..<300).contains(http.statusCode) {
                llmStatus = .ok("HTTP \(http.statusCode) · \(data.count) B")
                app.logger.info("Settings", "LLM endpoint OK · HTTP \(http.statusCode)")
            } else {
                llmStatus = .failed("HTTP \(http.statusCode)")
                app.logger.warn("Settings", "LLM endpoint HTTP \(http.statusCode)")
            }
        } catch {
            llmStatus = .failed(error.localizedDescription)
            app.logger.warn("Settings", "LLM check failed: \(error.localizedDescription)")
        }
    }

    private func fetchModels() async {
        guard !isFetchingModels else { return }
        isFetchingModels = true
        modelFetchFailed = false
        modelFetchMessage = nil
        defer { isFetchingModels = false }

        guard let url = LLMModelCatalog.modelsURL(baseURL: app.settingsStore.settings.llmBaseURL) else {
            modelFetchFailed = true
            modelFetchMessage = app.t("error.net.badURL")
            return
        }
        let draft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = draft.isEmpty ? app.settingsStore.apiKey : draft
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw NSError(domain: "GadgetCut.LLM", code: 0, userInfo: [
                    NSLocalizedDescriptionKey: app.t("settings.llm.test.noHTTP")
                ])
            }
            guard (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "GadgetCut.LLM", code: http.statusCode, userInfo: [
                    NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"
                ])
            }
            let models = try LLMModelCatalog.parse(data)
            app.settingsStore.settings.llmAvailableModels = models
            modelFetchMessage = app.t("settings.llm.modelsLoaded")
                .replacingOccurrences(of: "{count}", with: "\(models.count)")
            app.logger.info("Settings", "LLM models fetched · \(models.count) · \(url.absoluteString)")
        } catch {
            modelFetchFailed = true
            modelFetchMessage = app.t("settings.llm.modelsFailed") + " " + error.localizedDescription
            app.logger.warn("Settings", "LLM model fetch failed: \(error.localizedDescription)")
        }
    }

    private func loadReferenceScript() {
        let path = app.settingsStore.settings.voiceRefTextPath
        guard loadedScriptPath != path else { return }
        loadedScriptPath = path
        if let text = try? String(contentsOfFile: path, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            refScript = text
        } else if referenceExists {
            // A reference can be imported without a transcript; showing the
            // generic recording script there would misrepresent the sample.
            refScript = ""
        } else {
            refScript = app.t("settings.voice.recordScriptDefault")
        }
    }

    private func startReferenceRecording() {
        recordingError = nil
        voiceRecorder.clearError()
        let settings = app.settingsStore.settings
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
                app.logger.error("Settings", "\(appError.code) reference recording failed: \(appError.detail)")
            } catch {
                recordingError = AppError(.audio, 6, messageKey: "error.audio.recording", detail: error.localizedDescription)
                app.logger.error("Settings", "reference recording failed: \(error.localizedDescription)")
            }
        }
    }

    private func addPronunciation() {
        let source = newPronunciationSource.trimmingCharacters(in: .whitespacesAndNewlines)
        let spoken = newPronunciationSpoken.trimmingCharacters(in: .whitespacesAndNewlines)
        let example = newPronunciationExample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !spoken.isEmpty else { return }
        let entries = app.settingsStore.settings.pronunciationEntries
        guard !entries.contains(where: { $0.source.caseInsensitiveCompare(source) == .orderedSame }) else {
            dictionaryNotice = app.t("settings.voice.dictionaryDuplicate")
            return
        }
        app.settingsStore.settings.pronunciationEntries.append(
            PronunciationEntry(source: source, spoken: spoken, example: example)
        )
        newPronunciationSource = ""
        newPronunciationSpoken = ""
        newPronunciationExample = ""
        dictionaryNotice = app.t("settings.voice.dictionaryAdded")
            .replacingOccurrences(of: "{source}", with: source)
            .replacingOccurrences(of: "{spoken}", with: spoken)
        app.logger.info("Settings", "pronunciation entry added · \(source) → \(spoken)")
    }

    private func removePronunciation(_ entry: PronunciationEntry) {
        app.settingsStore.settings.pronunciationEntries.removeAll { $0.id == entry.id }
        dictionaryNotice = nil
        app.logger.info("Settings", "pronunciation entry removed · \(entry.source)")
    }

    private func testVoice(referenceScript: String? = nil) {
        guard voiceStatus != .testing else { return }
        voiceStatus = .testing
        let settings = app.settingsStore.settings
        let language = app.settingsStore.language
        let script = referenceScript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sentence = script.isEmpty
            ? L10n.string("settings.voice.testSentence", language: language)
            : script
        Task { @MainActor in
            let configuration = TTSService.configuration(settings: settings, language: language)
            // Use the app-wide service so a voice test does not load a second
            // copy of the multi-gigabyte model.
            let service = app.tts
            let started = Date()
            do {
                let result = try await service.synthesize(text: sentence, configuration: configuration)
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
                app.logger.info(
                    "Settings",
                    String(format: "voice test %@ · %.1fs audio · %.1fs wall · fallback=%@",
                           engine, result.duration, wall, result.usedFallback ? "yes" : "no")
                )
            } catch {
                if let appError = error as? AppError {
                    voiceStatus = .failed(app.localizedError(appError))
                } else {
                    voiceStatus = .failed(error.localizedDescription)
                }
                app.logger.warn("Settings", "voice test failed: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - PendingVoiceSample

/// A picked sample file, identified so `.sheet(item:)` presents exactly once
/// per file and always carries its URL. A bare `Bool` + optional URL could show
/// an empty sheet when the panel and the sheet overlapped.
private struct PendingVoiceSample: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

// MARK: - VoiceSampleImportSheet

/// Optional transcript for a sample picked from disk. A matching transcript
/// improves cloning quality, but an empty one is valid and falls back to
/// speaker-embedding only on the TTS side.
private struct VoiceSampleImportSheet: View {
    @EnvironmentObject private var app: AppState

    let fileName: String
    let sampleURL: URL?
    @Binding var script: String
    @Binding var importError: AppError?
    let onCancel: () -> Void
    let onImport: () -> Void

    @State private var phase: Phase = .idle
    @State private var transcribeTask: Task<Void, Never>?
    @StateObject private var playback = ImportSamplePlayback()

    private enum Phase: Equatable {
        case idle
        case running
        case filled
        case skipped
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.t("settings.voice.importTitle"))
                .font(.headline)
            HStack(spacing: 8) {
                Text(fileName)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Button {
                    if let sampleURL {
                        playback.toggle(url: sampleURL)
                    }
                } label: {
                    Label(
                        playback.isPlaying
                            ? app.t("settings.voice.importStop")
                            : app.t("settings.voice.importPlay"),
                        systemImage: playback.isPlaying ? "stop.circle.fill" : "play.circle"
                    )
                }
                .controlSize(.small)
                .disabled(sampleURL == nil)
                .help(app.t("settings.voice.importPlayHint"))
            }
            if playback.failed {
                Label(app.t("settings.voice.importPlayFailed"), systemImage: "speaker.slash.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Text(app.t("settings.voice.importScriptHint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            statusRow
            TextEditor(text: $script)
                .font(.system(size: 12))
                .frame(minHeight: 64, maxHeight: 96)
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            if let importError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                    Text(app.localizedError(importError))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button(app.t("common.cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(app.t("settings.voice.import"), action: onImport)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear { startTranscription() }
        .onDisappear {
            transcribeTask?.cancel()
            playback.stop()
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(app.t("settings.voice.transcribe.running"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .filled:
            Label(app.t("settings.voice.transcribe.filled"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .skipped:
            Label(app.t("settings.voice.transcribe.skipped"), systemImage: "text.cursor")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let message):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(app.t("settings.voice.transcribe.retry")) { startTranscription() }
                    .controlSize(.small)
            }
        }
    }

    /// Fills the script only when it is still empty: anything the user typed
    /// (before or during transcription) wins over the recognizer.
    private func startTranscription() {
        guard let sampleURL else { return }
        transcribeTask?.cancel()
        phase = .running
        transcribeTask = Task { @MainActor in
            let outcome = await WhisperTranscriber.transcribe(fileURL: sampleURL)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .text(let text):
                if script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    script = text
                    phase = .filled
                } else {
                    phase = .skipped
                }
            case .failure(let failure):
                phase = .failed(app.t(failure.messageKey))
            }
        }
    }
}

// MARK: - ImportSamplePlayback

/// Plays the sample picked for import, so the auto-filled transcript can be
/// checked by ear before it becomes the app-owned reference.
@MainActor
private final class ImportSamplePlayback: NSObject, ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var failed = false

    private var player: AVAudioPlayer?

    func toggle(url: URL) {
        if isPlaying {
            stop()
            return
        }
        failed = false
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            guard player.play() else {
                failed = true
                return
            }
            self.player = player
            isPlaying = true
        } catch {
            failed = true
        }
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
    }
}

extension ImportSamplePlayback: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.failed = true
        }
    }
}

// MARK: - Bundle helpers

extension Bundle {
    var buildNumber: String {
        (infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }
}
