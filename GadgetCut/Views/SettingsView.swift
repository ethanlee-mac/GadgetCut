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
    @State private var profileScript = ""
    @State private var loadedProfileID: UUID?
    @State private var recordingError: AppError?
    @State private var confirmReplaceProfile: VoiceProfile?
    @State private var confirmDeleteProfile: VoiceProfile?
    @State private var recordingProfileID: UUID?
    @State private var transcribingProfileID: UUID?
    @State private var profileNotice: String?
    @State private var autoTranscribeProgress: (done: Int, total: Int)?
    @State private var autoTranscribeSummary: String?
    @State private var newPronunciationSource = ""
    @State private var newPronunciationSpoken = ""
    @State private var newPronunciationExample = ""
    @State private var dictionaryNotice: String?
    @State private var voicePreview = VoicePreviewPlayer()
    @State private var voiceTestTask: Task<Void, Never>?
    @State private var testedProfileID: UUID?
    @State private var playingProfileID: UUID?
    @State private var voiceSection: VoiceSection = .library
    @State private var confirmReset = false
    @State private var introOutroNotice: String?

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

    private enum VoiceSection: String, CaseIterable, Identifiable {
        case library, engine, dictionary
        var id: String { rawValue }
        var titleKey: String { "settings.voice.section.\(rawValue)" }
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
            loadProfileScript()
        }
        .onChange(of: app.settingsStore.settings.activeVoiceProfileID) { _, _ in
            persistPendingProfileScript()
            loadProfileScript()
        }
        .onChange(of: voiceRecorder.lastRecording) { _, newValue in
            guard newValue != nil, let id = recordingProfileID else { return }
            updateProfileAfterRecording(id)
            recordingProfileID = nil
            loadProfileScript(for: id)
            profileNotice = app.t("settings.voice.profile.recorded")
        }
        .onChange(of: voiceRecorder.lastError) { _, newValue in
            if newValue != nil, !voiceRecorder.isRecording {
                recordingProfileID = nil
            }
        }
        .confirmationDialog(
            app.t("settings.voice.recordReplace"),
            isPresented: Binding(
                get: { confirmReplaceProfile != nil },
                set: { if !$0 { confirmReplaceProfile = nil } }
            ),
            presenting: confirmReplaceProfile
        ) { profile in
            Button(app.t("settings.voice.recordReplaceAction"), role: .destructive) {
                startProfileRecording(profile)
                confirmReplaceProfile = nil
            }
            Button(app.t("common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(app.t("settings.voice.recordReplaceHint"))
        }
        .confirmationDialog(
            app.t("settings.voice.profile.deleteConfirm"),
            isPresented: Binding(
                get: { confirmDeleteProfile != nil },
                set: { if !$0 { confirmDeleteProfile = nil } }
            ),
            presenting: confirmDeleteProfile
        ) { profile in
            Button(app.t("settings.voice.profile.deleteAction"), role: .destructive) {
                deleteProfile(profile)
                confirmDeleteProfile = nil
            }
            Button(app.t("common.cancel"), role: .cancel) {}
        } message: { profile in
            Text(
                app.t("settings.voice.profile.deleteHint")
                    .replacingOccurrences(of: "{name}", with: profile.name)
            )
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
        return VStack(spacing: 0) {
            Picker("", selection: $voiceSection) {
                ForEach(VoiceSection.allCases) { section in
                    Text(app.t(section.titleKey)).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 8)

            Form {
                if voiceSection == .engine {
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
                }

                if voiceSection == .library {
                Section {
                if voiceProfiles.isEmpty {
                    Text(app.t("settings.voice.profile.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(voiceProfiles) { profile in
                    profileRow(profile)
                }
                HStack(spacing: 8) {
                    Button {
                        pickSampleFiles()
                    } label: {
                        Label(app.t("settings.voice.profile.addSamples"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(voiceRecorder.isRecording || autoTranscribeProgress != nil)
                    .help(app.t("settings.voice.importHint"))

                    Button {
                        addAndRecordNewProfile()
                    } label: {
                        Label(app.t("settings.voice.profile.recordNew"), systemImage: "record.circle")
                    }
                    .disabled(voiceRecorder.isRecording)

                    Spacer()
                }
                if let profileNotice {
                    Label(profileNotice, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                if let progress = autoTranscribeProgress {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(
                            app.t("settings.voice.transcribe.autoRunning")
                                .replacingOccurrences(of: "{done}", with: "\(progress.done)")
                                .replacingOccurrences(of: "{total}", with: "\(progress.total)")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } else if let autoTranscribeSummary {
                    Label(autoTranscribeSummary, systemImage: "text.viewfinder")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text(app.t("settings.voice.profile.libraryHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text(app.t("settings.voice.profile.library"))
            }

            if let profile = activeVoiceProfile {
                Section {
                    Text(app.t("settings.voice.profile.scriptLabel"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $profileScript)
                        .font(.system(size: 12))
                        .frame(minHeight: 64, maxHeight: 96)
                        .padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    HStack {
                        Text(
                            app.t("settings.voice.recordScriptCount")
                                .replacingOccurrences(of: "{count}", with: "\(profileScript.count)")
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button(app.t("settings.voice.profile.saveScript")) {
                            saveProfileScript(notify: true)
                        }
                        .disabled(profileScript == VoiceProfileStore.transcript(for: profile))
                    }
                    HStack(spacing: 8) {
                        Button {
                            voicePreview.stop()
                            if voiceRecorder.isPlaying {
                                voiceRecorder.stopPlayback()
                            } else {
                                voiceRecorder.play(url: profile.refAudioURL)
                            }
                        } label: {
                            Label(
                                voiceRecorder.isPlaying
                                    ? app.t("settings.voice.playbackStop")
                                    : app.t("settings.voice.profile.play"),
                                systemImage: voiceRecorder.isPlaying ? "stop.circle" : "play.circle"
                            )
                        }
                        .disabled(!VoiceProfileStore.audioExists(profile) || voiceRecorder.isRecording)

                        Button {
                            if voicePreview.isPlaying {
                                voicePreview.stop()
                            } else {
                                testVoice(profileID: profile.id)
                            }
                        } label: {
                            Label(
                                voicePreview.isPlaying
                                    ? app.t("settings.voice.playbackStop")
                                    : app.t("settings.voice.recordPreview"),
                                systemImage: voicePreview.isPlaying ? "stop.circle" : "speaker.wave.2"
                            )
                        }
                        .disabled(
                            !VoiceProfileStore.audioExists(profile)
                                || voiceRecorder.isRecording
                                || voiceRecorder.isPlaying
                                || (voiceStatus == .testing && !voicePreview.isPlaying)
                        )
                        .help(app.t("settings.voice.recordPreviewHint"))

                        Button {
                            transcribeProfile(profile)
                        } label: {
                            HStack(spacing: 4) {
                                if transcribingProfileID == profile.id {
                                    ProgressView().controlSize(.mini)
                                }
                                Label(app.t("settings.voice.profile.transcribe"), systemImage: "text.viewfinder")
                            }
                        }
                        .disabled(
                            !VoiceProfileStore.audioExists(profile)
                                || transcribingProfileID != nil
                                || voiceRecorder.isRecording
                        )
                        .help(app.t("settings.voice.profile.transcribeHint"))

                        Button {
                            if voiceRecorder.isRecording, recordingProfileID == profile.id {
                                voiceRecorder.stop()
                            } else if VoiceProfileStore.audioExists(profile) {
                                confirmReplaceProfile = profile
                            } else {
                                startProfileRecording(profile)
                            }
                        } label: {
                            Label(
                                voiceRecorder.isRecording && recordingProfileID == profile.id
                                    ? app.t("settings.voice.recordStop")
                                    : (VoiceProfileStore.audioExists(profile)
                                        ? app.t("settings.voice.profile.reRecord")
                                        : app.t("settings.voice.profile.record")),
                                systemImage: voiceRecorder.isRecording && recordingProfileID == profile.id
                                    ? "stop.circle.fill"
                                    : "record.circle"
                            )
                        }
                        .disabled(voiceRecorder.isRecording && recordingProfileID != profile.id)

                        if voiceRecorder.isPlaying {
                            Text(app.t("settings.voice.recordPlaying"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    if voiceRecorder.isRecording, recordingProfileID == profile.id {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(.red)
                                .frame(width: 6, height: 6)
                            Text(voiceRecorder.elapsedText)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.red)
                            ProgressView(value: voiceRecorder.level)
                                .frame(width: 80)
                        }
                    }
                    statusView(voiceStatus)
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
                } header: {
                    Text(profile.name)
                } footer: {
                    Text(app.t("settings.voice.profile.detailHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            }

                if voiceSection == .engine {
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
            }

                if voiceSection == .dictionary {
                Section {
                    Toggle(app.t("settings.voice.symbolDimensions"), isOn: binding(\.ttsReadDimensions))
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("11 × 11 × 5 cm")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: symbolTokenWidth, alignment: .leading)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: symbolArrowWidth)
                        Text("가로 11, 세로 11, 높이 5")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(app.settingsStore.settings.ttsReadDimensions
                                ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 2)
                    .opacity(app.settingsStore.settings.ttsReadDimensions ? 1 : 0.55)
                    Text(app.t("settings.voice.symbolHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider().padding(.vertical, 2)

                    HStack(spacing: 10) {
                        Text(app.t("settings.voice.dictionarySource"))
                            .frame(width: symbolTokenWidth, alignment: .leading)
                        Text(app.t("settings.voice.symbolWord"))
                            .frame(width: symbolFieldWidth, alignment: .leading)
                        Text(app.t("settings.voice.symbolPreview"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                    normalizationRow(
                        code: "USD", amount: "8.11",
                        field: \.ttsDollarSpoken,
                        effective: rules.dollar
                    )
                    normalizationRow(
                        code: "KRW", amount: "12,000",
                        field: \.ttsWonSpoken,
                        effective: rules.won
                    )
                    normalizationRow(
                        code: "EUR", amount: "9.99",
                        field: \.ttsEuroSpoken,
                        effective: rules.euro
                    )
                } header: {
                    Text(app.t("settings.voice.symbolRules"))
                } footer: {
                    Text(app.t("settings.voice.symbolRulesHint"))
                        .font(.caption)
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
            }
            .formStyle(.grouped)
            .onAppear {
                // Fill scripts left blank by earlier imports too, not only the
                // batch that just finished, so opening the tab needs no buttons.
                startAutoTranscription(for: voiceProfiles)
            }
        }
        .onDisappear {
            voicePreview.stop()
            voiceRecorder.stopPlayback()
            playingProfileID = nil
        }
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

            introOutroSection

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

    // MARK: Intro/outro

    /// Channel-wide intro/outro files. They are seeded into new projects and
    /// can be pushed into the open project without touching its scenes.
    private var introOutroSection: some View {
        Section {
            ForEach(Aspect.allCases) { aspect in
                introOutroRow(aspect: aspect, isIntro: true)
                introOutroRow(aspect: aspect, isIntro: false)
            }
            Button(app.t("settings.introOutro.apply")) {
                if app.activeSession?.applyIntroOutroDefaultsToCurrentProject() == true {
                    introOutroNotice = app.t("settings.introOutro.applied")
                } else {
                    introOutroNotice = app.t("settings.introOutro.noProject")
                }
            }
            .disabled(app.activeSession == nil)
        } header: {
            Text(app.t("settings.introOutro.title"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.t("settings.introOutro.hint"))
                if let introOutroNotice {
                    Text(introOutroNotice)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func introOutroRow(aspect: Aspect, isIntro: Bool) -> some View {
        let path = app.settingsStore.settings.introOutroPath(for: aspect, isIntro: isIntro)
        let label = isIntro
            ? app.t("settings.introOutro.intro")
            : app.t("settings.introOutro.outro")
        return HStack(spacing: 8) {
            Text("\(aspect.label) · \(label)")
                .frame(width: 110, alignment: .leading)
            Text(path.isEmpty ? app.t("settings.introOutro.empty") : URL(fileURLWithPath: path).lastPathComponent)
                .font(.system(size: 11))
                .foregroundStyle(path.isEmpty ? .tertiary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button(app.t("settings.introOutro.choose")) {
                chooseIntroOutro(aspect: aspect, isIntro: isIntro)
            }
            Button(app.t("settings.introOutro.clear")) {
                app.settingsStore.settings.setIntroOutroPath("", for: aspect, isIntro: isIntro)
            }
            .disabled(path.isEmpty)
        }
    }

    private func chooseIntroOutro(aspect: Aspect, isIntro: Bool) {
        let panel = NSOpenPanel()
        panel.title = app.t(isIntro ? "settings.introOutro.chooseTitle.intro" : "settings.introOutro.chooseTitle.outro")
        panel.allowedContentTypes = [.movie, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        app.settingsStore.settings.setIntroOutroPath(url.path, for: aspect, isIntro: isIntro)
        introOutroNotice = nil
    }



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

    private let symbolTokenWidth: CGFloat = 104
    private let symbolFieldWidth: CGFloat = 84
    private let symbolArrowWidth: CGFloat = 12

    private var rules: SpeechTextNormalizer.Rules {
        app.settingsStore.settings.speechNormalizationRules
    }

    /// Shows the source token and the word that replaces it at synthesis time,
    /// so "USD 8.11" can be checked without exporting a clip. Blank fields fall
    /// back to the normalizer default, and the preview shows that default.
    private func normalizationRow(
        code: String,
        amount: String,
        field: WritableKeyPath<AppSettings, String>,
        effective: String
    ) -> some View {
        HStack(spacing: 10) {
            Text("\(code) \(amount)")
                .font(.system(size: 12, design: .monospaced))
                .frame(width: symbolTokenWidth, alignment: .leading)
            TextField("", text: binding(field))
                .textFieldStyle(.roundedBorder)
                .frame(width: symbolFieldWidth)
                .help(app.t("settings.voice.symbolWord"))
            HStack(spacing: 6) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(amount) \(effective)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Voice profiles

    private var voiceProfiles: [VoiceProfile] {
        app.settingsStore.settings.voiceProfiles
    }

    private var activeVoiceProfile: VoiceProfile? {
        app.settingsStore.settings.activeVoiceProfile
    }

    private func profileRow(_ profile: VoiceProfile) -> some View {
        let isActive = app.settingsStore.settings.activeVoiceProfileID == profile.id
        let hasAudio = VoiceProfileStore.audioExists(profile)
        return HStack(spacing: 8) {
            Button {
                selectProfile(profile)
            } label: {
                Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(app.t("settings.voice.profile.select"))

            TextField(
                app.t("settings.voice.profile.nameLabel"),
                text: profileNameBinding(profile.id)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .frame(maxWidth: 200, alignment: .leading)

            Image(systemName: hasAudio ? "waveform" : "exclamationmark.triangle.fill")
                .foregroundStyle(hasAudio ? Color.green : Color.orange)
                .help(app.t(hasAudio
                    ? "settings.voice.profile.audioReady"
                    : "settings.voice.profile.audioMissing"))

            if profile.hasTranscript {
                Image(systemName: "text.alignleft")
                    .foregroundStyle(.secondary)
                    .help(app.t("settings.voice.profile.hasScript"))
            }

            Spacer(minLength: 8)

            Button {
                playReference(profile)
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless)
            .disabled(!hasAudio || voiceRecorder.isRecording)
            .help(app.t("settings.voice.profile.play"))

            Button {
                confirmDeleteProfile = profile
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .disabled(voiceRecorder.isRecording || transcribingProfileID != nil)
            .help(app.t("settings.voice.profile.deleteAction"))
        }
    }

    private func profileNameBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: {
                app.settingsStore.settings.voiceProfiles
                    .first { $0.id == id }?.name ?? ""
            },
            set: { newValue in
                updateProfile(id) { $0.name = newValue }
            }
        )
    }

    private func selectProfile(_ profile: VoiceProfile) {
        guard !voiceRecorder.isRecording else { return }
        app.settingsStore.settings.activeVoiceProfileID = profile.id
        loadProfileScript(for: profile.id)
        voiceStatus = .idle
        recordingError = nil
    }

    private func updateProfile(_ id: UUID, _ mutate: (inout VoiceProfile) -> Void) {
        guard let index = app.settingsStore.settings.voiceProfiles
            .firstIndex(where: { $0.id == id }) else { return }
        mutate(&app.settingsStore.settings.voiceProfiles[index])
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

    // MARK: Voice library

    private func pickSampleFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio]
        panel.message = app.t("settings.voice.profile.importPanel")
        panel.prompt = app.t("settings.voice.import")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        guard !urls.isEmpty else { return }

        var imported: [VoiceProfileStore.ImportResult] = []
        var failed: [String] = []
        for url in urls {
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                failed.append(url.lastPathComponent)
                continue
            }
            do {
                let result = try VoiceProfileStore.importSample(
                    from: url,
                    existingNames: app.settingsStore.settings.voiceProfiles.map(\.name)
                )
                app.settingsStore.settings.voiceProfiles.append(result.profile)
                imported.append(result)
                app.logger.info(
                    "Settings",
                    String(format: "voice profile imported · %@ · %.1fs", result.profile.name, result.duration)
                )
            } catch {
                failed.append(url.lastPathComponent)
                app.logger.warn(
                    "Settings",
                    "voice profile import failed · \(url.lastPathComponent) · \(error.localizedDescription)"
                )
            }
        }

        if let first = imported.first {
            app.settingsStore.settings.activeVoiceProfileID = first.profile.id
            loadProfileScript(for: first.profile.id)
            recordingError = nil
        }
        if !failed.isEmpty {
            recordingError = AppError(
                .audio, 11,
                messageKey: imported.isEmpty
                    ? "error.audio.referenceImport"
                    : "settings.voice.profile.importPartial",
                detail: failed.joined(separator: ", ")
            )
        }
        if !imported.isEmpty {
            profileNotice = app.t("settings.voice.profile.imported")
                .replacingOccurrences(of: "{count}", with: "\(imported.count)")
            startAutoTranscription(for: imported.map(\.profile))
        }
    }

    /// Import leaves `ref.txt` empty; fill it right away so the user only has
    /// to correct the text. Samples are transcribed one at a time because each
    /// whisper-cli launch loads the model from disk. A missing binary/model,
    /// silence, or a failed run keeps the manual button and typing as fallback.
    private func startAutoTranscription(for profiles: [VoiceProfile]) {
        guard autoTranscribeProgress == nil, transcribingProfileID == nil else { return }
        let pending = profiles.filter { profile in
            VoiceProfileStore.audioExists(profile)
                && VoiceProfileStore.transcript(for: profile)
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !pending.isEmpty else { return }
        if let key = WhisperTranscriber.availability().messageKey {
            autoTranscribeSummary = app.t(key)
            app.logger.warn("Settings", "auto transcription skipped · \(key)")
            return
        }

        autoTranscribeSummary = nil
        autoTranscribeProgress = (0, pending.count)
        Task { @MainActor in
            var filled = 0
            var failed: [String] = []
            for (index, profile) in pending.enumerated() {
                autoTranscribeProgress = (index, pending.count)
                transcribingProfileID = profile.id
                let outcome = await WhisperTranscriber.transcribe(fileURL: profile.refAudioURL)
                transcribingProfileID = nil
                switch outcome {
                case .text(let text):
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        failed.append(profile.name)
                        continue
                    }
                    // Never overwrite text the user typed while the batch ran.
                    let typed = loadedProfileID == profile.id
                        ? profileScript.trimmingCharacters(in: .whitespacesAndNewlines)
                        : ""
                    if !typed.isEmpty
                        || !VoiceProfileStore.transcript(for: profile)
                            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        filled += 1
                        continue
                    }
                    do {
                        try VoiceProfileStore.writeTranscript(trimmed, to: profile)
                        updateProfile(profile.id) { $0.updatedAt = Date().timeIntervalSince1970 }
                        if loadedProfileID == profile.id,
                           profileScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            profileScript = trimmed
                        }
                        filled += 1
                    } catch {
                        failed.append(profile.name)
                        app.logger.warn(
                            "Settings",
                            "auto transcript save failed · \(profile.name) · \(error.localizedDescription)"
                        )
                    }
                case .failure(let failure):
                    failed.append(profile.name)
                    app.logger.warn(
                        "Settings",
                        "auto transcription failed · \(profile.name) · \(failure.messageKey)"
                    )
                }
            }
            autoTranscribeProgress = nil
            if filled == pending.count {
                autoTranscribeSummary = app.t("settings.voice.transcribe.autoDone")
                    .replacingOccurrences(of: "{count}", with: "\(filled)")
            } else {
                autoTranscribeSummary = app.t("settings.voice.transcribe.autoPartial")
                    .replacingOccurrences(of: "{done}", with: "\(filled)")
                    .replacingOccurrences(of: "{total}", with: "\(pending.count)")
            }
            app.logger.info(
                "Settings",
                "auto transcription finished · \(filled)/\(pending.count) · failed: \(failed.joined(separator: ", "))"
            )
        }
    }

    private func addAndRecordNewProfile() {
        guard !voiceRecorder.isRecording else { return }
        let name = VoiceProfileStore.uniqueName(
            app.t("settings.voice.profile.newName"),
            existing: app.settingsStore.settings.voiceProfiles.map(\.name)
        )
        let script = app.t("settings.voice.recordScriptDefault")
        let profile = VoiceProfileStore.makeProfile(name: name, source: .recorded, script: script)
        app.settingsStore.settings.voiceProfiles.append(profile)
        app.settingsStore.settings.activeVoiceProfileID = profile.id
        profileScript = script
        loadedProfileID = profile.id
        startProfileRecording(profile)
    }

    private func startProfileRecording(_ profile: VoiceProfile) {
        recordingError = nil
        voiceRecorder.clearError()
        let script = profileScript.trimmingCharacters(in: .whitespacesAndNewlines)
        let scriptText = script.isEmpty ? app.t("settings.voice.recordScriptDefault") : script
        let audioURL = profile.refAudioURL
        let textURL = profile.refTextURL
        recordingProfileID = profile.id
        Task { @MainActor in
            do {
                try await voiceRecorder.start(
                    script: scriptText,
                    audioDestination: audioURL,
                    textDestination: textURL
                )
                loadedProfileID = profile.id
                profileNotice = nil
                app.logger.info("Settings", "voice profile recording started · \(profile.name)")
            } catch let appError as AppError {
                recordingProfileID = nil
                recordingError = appError
                app.logger.error("Settings", "\(appError.code) profile recording failed: \(appError.detail)")
            } catch {
                recordingProfileID = nil
                recordingError = AppError(
                    .audio, 6,
                    messageKey: "error.audio.recording",
                    detail: error.localizedDescription
                )
                app.logger.error("Settings", "profile recording failed: \(error.localizedDescription)")
            }
        }
    }

    private func updateProfileAfterRecording(_ id: UUID) {
        guard let recording = voiceRecorder.lastRecording else { return }
        updateProfile(id) {
            $0.source = VoiceReferenceSource.recorded.rawValue
            $0.sourceName = ""
            $0.updatedAt = Date().timeIntervalSince1970
        }
        app.logger.info(
            "Settings",
            String(format: "voice profile recorded · %.1fs", recording.duration)
        )
    }

    private func saveProfileScript(notify: Bool) {
        guard let profile = activeVoiceProfile else { return }
        do {
            try VoiceProfileStore.writeTranscript(profileScript, to: profile)
            updateProfile(profile.id) { $0.updatedAt = Date().timeIntervalSince1970 }
            loadedProfileID = profile.id
            if notify {
                profileNotice = app.t("settings.voice.profile.scriptSaved")
                recordingError = nil
            }
            app.logger.info(
                "Settings",
                "voice profile script saved · \(profile.name) · \(profileScript.count) chars"
            )
        } catch {
            recordingError = AppError(
                .store, 4,
                messageKey: "settings.voice.profile.scriptSaveFailed",
                detail: error.localizedDescription
            )
        }
    }

    private func transcribeProfile(_ profile: VoiceProfile) {
        guard transcribingProfileID == nil else { return }
        transcribingProfileID = profile.id
        recordingError = nil
        profileNotice = nil
        Task { @MainActor in
            defer { transcribingProfileID = nil }
            switch await WhisperTranscriber.transcribe(fileURL: profile.refAudioURL) {
            case .text(let text):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    recordingError = AppError(
                        .audio, 12,
                        messageKey: "settings.voice.transcribe.empty",
                        detail: profile.name
                    )
                    return
                }
                do {
                    try VoiceProfileStore.writeTranscript(trimmed, to: profile)
                    updateProfile(profile.id) { $0.updatedAt = Date().timeIntervalSince1970 }
                    if app.settingsStore.settings.activeVoiceProfileID == profile.id {
                        profileScript = trimmed
                        loadedProfileID = profile.id
                    }
                    profileNotice = app.t("settings.voice.profile.transcribed")
                    app.logger.info(
                        "Settings",
                        "voice profile transcribed · \(profile.name) · \(trimmed.count) chars"
                    )
                } catch {
                    recordingError = AppError(
                        .store, 5,
                        messageKey: "settings.voice.profile.scriptSaveFailed",
                        detail: error.localizedDescription
                    )
                }
            case .failure(let failure):
                recordingError = AppError(
                    .audio, 12,
                    messageKey: failure.messageKey,
                    detail: profile.name
                )
                app.logger.warn(
                    "Settings",
                    "voice profile transcription failed · \(profile.name) · \(failure.messageKey)"
                )
            }
        }
    }

    private func deleteProfile(_ profile: VoiceProfile) {
        do {
            try VoiceProfileStore.delete(profile)
        } catch {
            recordingError = AppError(
                .store, 6,
                messageKey: "settings.voice.profile.deleteFailed",
                detail: error.localizedDescription
            )
            return
        }
        if voiceRecorder.isPlaying { voiceRecorder.stopPlayback() }
        app.settingsStore.settings.voiceProfiles.removeAll { $0.id == profile.id }
        if app.settingsStore.settings.activeVoiceProfileID == profile.id {
            app.settingsStore.settings.activeVoiceProfileID =
                app.settingsStore.settings.voiceProfiles.first?.id
        }
        loadedProfileID = nil
        loadProfileScript()
        profileNotice = app.t("settings.voice.profile.deleted")
            .replacingOccurrences(of: "{name}", with: profile.name)
        app.logger.info("Settings", "voice profile deleted · \(profile.name)")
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

    private func loadProfileScript() {
        loadProfileScript(for: app.settingsStore.settings.activeVoiceProfileID)
    }

    /// Saves edits made to the profile that is being switched away from.
    /// Without this, selecting another voice silently discarded the text the
    /// user had typed but not yet saved. Profiles without audio and without a
    /// stored script keep the placeholder text unsaved on purpose.
    private func persistPendingProfileScript() {
        guard let id = loadedProfileID,
              let profile = app.settingsStore.settings.voiceProfile(id: id),
              profile.id != app.settingsStore.settings.activeVoiceProfileID else { return }
        let stored = VoiceProfileStore.transcript(for: profile)
        guard VoiceProfileStore.audioExists(profile) || !stored.isEmpty else { return }
        guard profileScript != stored else { return }
        do {
            try VoiceProfileStore.writeTranscript(profileScript, to: profile)
            updateProfile(profile.id) { $0.updatedAt = Date().timeIntervalSince1970 }
            app.logger.info(
                "Settings",
                "voice profile script autosaved on switch · \(profile.name) · \(profileScript.count) chars"
            )
        } catch {
            app.logger.warn("Settings", "voice profile script autosave failed: \(error.localizedDescription)")
        }
    }

    /// Mirrors the script that will be sent as `ref_text`. A sample imported
    /// without a transcript stays empty: the generic recording script would
    /// misrepresent the sample and weaken cloning.
    private func loadProfileScript(for id: UUID?) {
        guard let profile = app.settingsStore.settings.voiceProfile(id: id) else {
            profileScript = ""
            loadedProfileID = nil
            return
        }
        guard loadedProfileID != profile.id else { return }
        loadedProfileID = profile.id
        let existing = VoiceProfileStore.transcript(for: profile)
        if VoiceProfileStore.audioExists(profile) || !existing.isEmpty {
            profileScript = existing
        } else {
            profileScript = app.t("settings.voice.recordScriptDefault")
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

    /// Reference and synthesized samples share the speakers, so one always
    /// silences the other.
    private func playReference(_ profile: VoiceProfile) {
        voicePreview.stop()
        voiceRecorder.play(url: profile.refAudioURL)
    }

    private func testVoice(profileID: UUID?) {
        guard voiceStatus != .testing else { return }
        voiceRecorder.stopPlayback()
        voiceStatus = .testing
        let settings = app.settingsStore.settings
        let language = app.settingsStore.language
        let profile = settings.voiceProfile(id: profileID)
        let script = profile.map { VoiceProfileStore.transcript(for: $0) } ?? ""
        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = trimmed.isEmpty
            ? L10n.string("settings.voice.testSentence", language: language)
            : trimmed
        Task { @MainActor in
            let configuration = TTSService.configuration(
                settings: settings,
                language: language,
                voiceProfileID: profile?.id
            )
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
                voicePreview.play(url: result.url)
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

// MARK: - Bundle helpers

extension Bundle {
    var buildNumber: String {
        (infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }
}
