import AppKit
import SwiftUI

// MARK: - SettingsView

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    @State private var tab: SettingsTab = .general
    @State private var apiKeyDraft = ""
    @State private var llmStatus: ConnectionStatus = .idle
    @State private var voiceStatus: ConnectionStatus = .idle
    @State private var refCopyMessage: String?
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
        .onAppear { apiKeyDraft = model.settingsStore.apiKey }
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
                TextField(model.t("settings.llm.model"), text: binding(\.llmModel), prompt: Text("glm-5.3-flash"))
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
        let report = TTSService().setupReport(configuration: model.voiceConfiguration)
        return Form {
            Section(model.t("settings.voice.model")) {
                pathRow(
                    title: model.t("settings.voice.modelPath"),
                    path: binding(\.ttsModelPath),
                    chooseDirectory: true,
                    exists: report.resolvedModelPath != nil
                )
                if let resolved = report.resolvedModelPath, report.usesFallbackModel {
                    Label(
                        model.t("settings.voice.modelFallback").replacingOccurrences(of: "{path}", with: resolved),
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
                Text(model.t("settings.voice.modelHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                HStack {
                    Button(model.t("settings.voice.copyRef")) {
                        copyReferenceFromGadgetMaker()
                    }
                    Button(model.t("settings.voice.test")) {
                        testVoice()
                    }
                    statusView(voiceStatus)
                    Spacer()
                }
                if let refCopyMessage {
                    Text(refCopyMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(model.t("settings.voice.refHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t("settings.voice.speech")) {
                Toggle(model.t("settings.voice.normalization"), isOn: binding(\.ttsNormalizationEnabled))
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
        }
        .formStyle(.grouped)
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
            guard var base = URL(string: model.settingsStore.settings.llmBaseURL) else {
                llmStatus = .failed(model.t("error.net.badURL"))
                return
            }
            if base.path.hasSuffix("/chat/completions") {
                base.deleteLastPathComponent()
            }
            if !base.path.hasSuffix("/models") {
                base.appendPathComponent("models")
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

    private func testVoice() {
        voiceStatus = .testing
        let settings = model.settingsStore.settings
        let language = model.settingsStore.language
        let sentence = L10n.string("settings.voice.testSentence", language: language)
        Task { @MainActor in
            let configuration = TTSService.Configuration(
                modelPath: settings.ttsModelPath,
                venvPath: settings.ttsVenvPath,
                refAudioPath: settings.voiceRefPath,
                refTextPath: settings.voiceRefTextPath,
                language: language.resolvedCode == "ko" ? "Korean" : "English",
                speed: settings.ttsSpeed,
                applyDictionary: settings.ttsNormalizationEnabled,
                allowFallback: settings.ttsFallbackEnabled
            )
            let service = TTSService()
            let started = Date()
            do {
                let result = try await service.synthesize(text: sentence, configuration: configuration)
                await service.shutdown()
                let engine = result.engine == .qwen ? "Qwen3-TTS" : "macOS say"
                let wall = Date().timeIntervalSince(started)
                voiceStatus = .ok(String(
                    format: "%@ · %.1fs audio · %.1fs wall",
                    engine, result.duration, wall
                ))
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

    private func copyReferenceFromGadgetMaker() {
        let sourceDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GadgetMaker/tts/voice-ref")
        let sourceWav = sourceDir.appendingPathComponent("ref.wav")
        let sourceTxt = sourceDir.appendingPathComponent("ref.txt")
        guard FileManager.default.fileExists(atPath: sourceWav.path) else {
            refCopyMessage = model.t("settings.voice.copyMissing")
            return
        }
        let destinationDir = URL(fileURLWithPath: model.settingsStore.settings.voiceRefPath).deletingLastPathComponent()
        let destinationWav = destinationDir.appendingPathComponent("ref.wav")
        let destinationTxt = destinationDir.appendingPathComponent("ref.txt")
        do {
            try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            var copied: [String] = []
            if !FileManager.default.fileExists(atPath: destinationWav.path) {
                try FileManager.default.copyItem(at: sourceWav, to: destinationWav)
                copied.append("ref.wav")
            }
            if FileManager.default.fileExists(atPath: sourceTxt.path),
               !FileManager.default.fileExists(atPath: destinationTxt.path) {
                try FileManager.default.copyItem(at: sourceTxt, to: destinationTxt)
                copied.append("ref.txt")
            }
            if copied.isEmpty {
                refCopyMessage = model.t("settings.voice.copyExists")
            } else {
                refCopyMessage = model.t("settings.voice.copyDone") + " " + copied.joined(separator: ", ")
                model.logger.info("Settings", "copied voice reference: \(copied.joined(separator: ","))")
            }
        } catch {
            refCopyMessage = error.localizedDescription
            model.logger.error("Settings", "voice reference copy failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Bundle helpers

extension Bundle {
    var buildNumber: String {
        (infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }
}
