import Foundation

// MARK: - AppSettings

struct AppSettings: Codable, Equatable {
    var language: AppLanguage = .system
    var llmBaseURL: String = "https://open.bigmodel.cn/api/paas/v4"
    var llmModel: String = "glm-5.3-flash"
    var llmTemperature: Double = 0.7
    var ttsModelPath: String = NSString(string: "~/Documents/Files/Qwen3-TTS-12Hz-1.7B-Base-bf16").expandingTildeInPath
    var ttsVenvPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/venv").expandingTildeInPath
    var voiceRefPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav").expandingTildeInPath
    var voiceRefTextPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.txt").expandingTildeInPath
    var outputFolder: String = NSString(string: "~/Movies/GadgetCut").expandingTildeInPath
    var stylePresetID: String = StylePreset.pricePunch.id
    var safeZoneInset: Double = 0.06
    var bgmPath: String = ""
    var bgmVolumeDB: Double = -22
    var bgmDucking: Bool = true
    var useIntroOutro: Bool = true
    var autoDownloadMedia: Bool = true
    var includeProductVideo: Bool = true
    var skipLowResolution: Bool = false
    var ttsFallbackEnabled: Bool = true
    var ttsNormalizationEnabled: Bool = true
    var ttsSpeed: Double = 1.0

    static let defaultsKey = "GadgetCut.settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }
}

// MARK: - SettingsStore

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            settings.save()
            if oldValue.language != settings.language {
                NotificationCenter.default.post(name: .gadgetCutLanguageChanged, object: nil)
            }
            if oldValue.llmBaseURL != settings.llmBaseURL || oldValue.llmModel != settings.llmModel {
                DebugLogger.shared.info("Settings", "LLM provider changed to \(settings.llmModel)")
            }
        }
    }

    @Published var apiKey: String

    init() {
        settings = AppSettings.load()
        apiKey = Keychain.get(account: Keychain.llmAPIKeyAccount) ?? ""
    }

    func saveAPIKey(_ key: String) {
        apiKey = key
        Keychain.set(key, account: Keychain.llmAPIKeyAccount)
        DebugLogger.shared.info("Settings", "API key \(key.isEmpty ? "cleared" : "saved")")
    }

    var language: AppLanguage { settings.language }

    func t(_ key: String) -> String {
        L10n.string(key, language: settings.language)
    }
}

extension Notification.Name {
    static let gadgetCutLanguageChanged = Notification.Name("GadgetCut.languageChanged")
}
