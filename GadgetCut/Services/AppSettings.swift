import Foundation

// MARK: - AppSettings

struct AppSettings: Codable, Equatable {
    var language: AppLanguage = .system
    var llmBaseURL: String = "https://open.bigmodel.cn/api/paas/v4"
    var llmModel: String = "glm-5.3-flash"
    var llmAvailableModels: [String] = []
    var llmTemperature: Double = 0.7
    var ttsModelPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/models").expandingTildeInPath
    var ttsVenvPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/venv").expandingTildeInPath
    var voiceRefPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav").expandingTildeInPath
    var voiceRefTextPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.txt").expandingTildeInPath
    var outputFolder: String = NSString(string: "~/Movies/GadgetCut").expandingTildeInPath
    var stylePresetID: String = StylePreset.pricePunch.id
    var channelName: String = ""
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
    var exportSRT: Bool = true
    var exportDescription: Bool = true
    var exportThumbnail: Bool = true
    var pronunciationEntries: [PronunciationEntry] = PronunciationDictionary.defaults
    var pronunciationDefaultsVersion: Int = PronunciationDictionary.currentDefaultsVersion

    static let defaultsKey = "GadgetCut.settings.v1"

    init() {}

    /// Decodes with defaults for keys added after the first release. Without
    /// this, a new non-optional setting would make `load()` fall back to the
    /// whole defaults object and silently discard the user's configuration.
    init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? language
        llmBaseURL = try container.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? llmBaseURL
        llmModel = try container.decodeIfPresent(String.self, forKey: .llmModel) ?? llmModel
        llmAvailableModels = try container.decodeIfPresent([String].self, forKey: .llmAvailableModels) ?? llmAvailableModels
        llmTemperature = try container.decodeIfPresent(Double.self, forKey: .llmTemperature) ?? llmTemperature
        ttsModelPath = try container.decodeIfPresent(String.self, forKey: .ttsModelPath) ?? ttsModelPath
        ttsVenvPath = try container.decodeIfPresent(String.self, forKey: .ttsVenvPath) ?? ttsVenvPath
        voiceRefPath = try container.decodeIfPresent(String.self, forKey: .voiceRefPath) ?? voiceRefPath
        voiceRefTextPath = try container.decodeIfPresent(String.self, forKey: .voiceRefTextPath) ?? voiceRefTextPath
        outputFolder = try container.decodeIfPresent(String.self, forKey: .outputFolder) ?? outputFolder
        stylePresetID = try container.decodeIfPresent(String.self, forKey: .stylePresetID) ?? stylePresetID
        channelName = try container.decodeIfPresent(String.self, forKey: .channelName) ?? channelName
        safeZoneInset = try container.decodeIfPresent(Double.self, forKey: .safeZoneInset) ?? safeZoneInset
        bgmPath = try container.decodeIfPresent(String.self, forKey: .bgmPath) ?? bgmPath
        bgmVolumeDB = try container.decodeIfPresent(Double.self, forKey: .bgmVolumeDB) ?? bgmVolumeDB
        bgmDucking = try container.decodeIfPresent(Bool.self, forKey: .bgmDucking) ?? bgmDucking
        useIntroOutro = try container.decodeIfPresent(Bool.self, forKey: .useIntroOutro) ?? useIntroOutro
        autoDownloadMedia = try container.decodeIfPresent(Bool.self, forKey: .autoDownloadMedia) ?? autoDownloadMedia
        includeProductVideo = try container.decodeIfPresent(Bool.self, forKey: .includeProductVideo) ?? includeProductVideo
        skipLowResolution = try container.decodeIfPresent(Bool.self, forKey: .skipLowResolution) ?? skipLowResolution
        ttsFallbackEnabled = try container.decodeIfPresent(Bool.self, forKey: .ttsFallbackEnabled) ?? ttsFallbackEnabled
        ttsNormalizationEnabled = try container.decodeIfPresent(Bool.self, forKey: .ttsNormalizationEnabled) ?? ttsNormalizationEnabled
        ttsSpeed = try container.decodeIfPresent(Double.self, forKey: .ttsSpeed) ?? ttsSpeed
        exportSRT = try container.decodeIfPresent(Bool.self, forKey: .exportSRT) ?? exportSRT
        exportDescription = try container.decodeIfPresent(Bool.self, forKey: .exportDescription) ?? exportDescription
        exportThumbnail = try container.decodeIfPresent(Bool.self, forKey: .exportThumbnail) ?? exportThumbnail
        pronunciationEntries = try container.decodeIfPresent([PronunciationEntry].self, forKey: .pronunciationEntries) ?? pronunciationEntries
        let storedVersion = try container.decodeIfPresent(Int.self, forKey: .pronunciationDefaultsVersion) ?? 1
        if storedVersion < PronunciationDictionary.currentDefaultsVersion {
            pronunciationEntries = PronunciationDictionary.migrate(pronunciationEntries, from: storedVersion)
        }
        pronunciationDefaultsVersion = PronunciationDictionary.currentDefaultsVersion
    }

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
