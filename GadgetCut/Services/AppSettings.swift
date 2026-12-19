import Foundation

// MARK: - VoiceReferenceSource

/// How the active `ref.wav` was produced. Stored as `AppSettings.voiceRefSource`.
enum VoiceReferenceSource: String {
    case recorded
    case imported
}

// MARK: - AppSettings

struct AppSettings: Codable, Equatable {
    var language: AppLanguage = .system
    var llmBaseURL: String = "https://open.bigmodel.cn/api/paas/v4"
    var llmModel: String = "glm-5.3-flash"
    var llmAvailableModels: [String] = []
    var llmTemperature: Double = 0.7
    var ttsEngine: TTSEngine = .qwen
    var ttsModelPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/models").expandingTildeInPath
    /// Empty means "scan the known model folders" and use the first VoxCPM2.
    var ttsVoxModelPath: String = ""
    var ttsVenvPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/venv").expandingTildeInPath
    // Qwen3-TTS sampling. `qwenLanguage` is "app" (follow the UI language),
    // "auto", "korean" or "english".
    var qwenLanguage: String = "app"
    var qwenTemperature: Double = 0.70
    var qwenTopP: Double = 0.90
    var qwenTopK: Int = 0
    var qwenRepetitionPenalty: Double = 1.5
    var qwenMaxTokens: Int = 0
    // VoxCPM2 generation.
    var voxInferenceSteps: Int = 10
    var voxCFG: Double = 2.0
    var voxWarmupPatches: Int = 0
    var voxMaxTokens: Int = 0
    var voxVoiceDesignEnabled: Bool = false
    var voxVoiceDesign: String = ""
    var voiceRefPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav").expandingTildeInPath
    var voiceRefTextPath: String = NSString(string: "~/Library/Application Support/GadgetCut/tts/voice-ref/ref.txt").expandingTildeInPath
    /// How the active reference was created: `VoiceReferenceSource.rawValue`.
    /// Empty for references made before this was recorded; the UI then shows a
    /// neutral "current reference" label instead of guessing.
    var voiceRefSource: String = ""
    /// Original file name of an imported sample, so the settings pane can show
    /// which file is currently cloned. Empty for recordings.
    var voiceRefSourceName: String = ""
    /// Unix time the reference was last replaced; 0 when unknown.
    var voiceRefUpdatedAt: Double = 0
    /// App-wide voice library. The legacy single reference is adopted as a
    /// profile on first launch, so existing users keep their cloned voice.
    var voiceProfiles: [VoiceProfile] = []
    /// Voice used by projects that do not pick their own.
    var activeVoiceProfileID: UUID?
    /// Set once the legacy reference has been reconciled, so deleting every
    /// profile does not resurrect the old one on the next launch. New settings
    /// start migrated; only payloads written before the library existed are
    /// decoded with `false` and trigger the one-time adoption.
    var voiceProfilesMigrated: Bool = true
    var outputFolder: String = NSString(string: "~/Movies/GadgetCut").expandingTildeInPath
    /// Managed folder that holds every saved project.
    var libraryPath: String = NSString(string: "~/Documents/GadgetCut").expandingTildeInPath
    var stylePresetID: String = StylePreset.pricePunch.id
    var channelName: String = ""
    var safeZoneInset: Double = 0.06
    var bgmPath: String = ""
    var bgmVolumeDB: Double = -22
    var bgmDucking: Bool = true
    var useIntroOutro: Bool = true
    /// Default intro/outro files, one pair per ratio. Empty means "not set",
    /// so new projects do not gain an empty asset. Projects copy the file into
    /// their own package on save, so moving the original later is safe.
    var introPathLandscape: String = ""
    var outroPathLandscape: String = ""
    var introPathPortrait: String = ""
    var outroPathPortrait: String = ""
    var autoDownloadMedia: Bool = true
    var includeProductVideo: Bool = true
    var skipLowResolution: Bool = false
    var ttsFallbackEnabled: Bool = true
    var ttsNormalizationEnabled: Bool = true
    var ttsDollarSpoken: String = "달러"
    var ttsWonSpoken: String = "원"
    var ttsEuroSpoken: String = "유로"
    var ttsReadDimensions: Bool = true
    var ttsSpeed: Double = 1.0
    var exportSRT: Bool = true
    var exportDescription: Bool = true
    var exportThumbnail: Bool = true
    var pronunciationEntries: [PronunciationEntry] = PronunciationDictionary.defaults
    var pronunciationDefaultsVersion: Int = PronunciationDictionary.currentDefaultsVersion

    static let defaultsKey = "GadgetCut.settings.v1"

    /// Settings > Voice exposes the spoken money words. Blank fields fall back
    /// to the default so a half-finished edit cannot leave a bare number.
    func introOutroPath(for aspect: Aspect, isIntro: Bool) -> String {
        switch (aspect, isIntro) {
        case (.landscape, true): return introPathLandscape
        case (.landscape, false): return outroPathLandscape
        case (.portrait, true): return introPathPortrait
        case (.portrait, false): return outroPathPortrait
        }
    }

    mutating func setIntroOutroPath(_ path: String, for aspect: Aspect, isIntro: Bool) {
        switch (aspect, isIntro) {
        case (.landscape, true): introPathLandscape = path
        case (.landscape, false): outroPathLandscape = path
        case (.portrait, true): introPathPortrait = path
        case (.portrait, false): outroPathPortrait = path
        }
    }

    var speechNormalizationRules: SpeechTextNormalizer.Rules {
        var rules = SpeechTextNormalizer.Rules.default
        rules.dollar = Self.spokenWord(ttsDollarSpoken, fallback: rules.dollar)
        rules.won = Self.spokenWord(ttsWonSpoken, fallback: rules.won)
        rules.euro = Self.spokenWord(ttsEuroSpoken, fallback: rules.euro)
        rules.readsDimensions = ttsReadDimensions
        return rules
    }

    private static func spokenWord(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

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
        ttsEngine = try container.decodeIfPresent(TTSEngine.self, forKey: .ttsEngine) ?? ttsEngine
        ttsVoxModelPath = try container.decodeIfPresent(String.self, forKey: .ttsVoxModelPath) ?? ttsVoxModelPath
        ttsVenvPath = try container.decodeIfPresent(String.self, forKey: .ttsVenvPath) ?? ttsVenvPath
        qwenLanguage = try container.decodeIfPresent(String.self, forKey: .qwenLanguage) ?? qwenLanguage
        qwenTemperature = try container.decodeIfPresent(Double.self, forKey: .qwenTemperature) ?? qwenTemperature
        qwenTopP = try container.decodeIfPresent(Double.self, forKey: .qwenTopP) ?? qwenTopP
        qwenTopK = try container.decodeIfPresent(Int.self, forKey: .qwenTopK) ?? qwenTopK
        qwenRepetitionPenalty = try container.decodeIfPresent(Double.self, forKey: .qwenRepetitionPenalty) ?? qwenRepetitionPenalty
        qwenMaxTokens = try container.decodeIfPresent(Int.self, forKey: .qwenMaxTokens) ?? qwenMaxTokens
        voxInferenceSteps = try container.decodeIfPresent(Int.self, forKey: .voxInferenceSteps) ?? voxInferenceSteps
        voxCFG = try container.decodeIfPresent(Double.self, forKey: .voxCFG) ?? voxCFG
        voxWarmupPatches = try container.decodeIfPresent(Int.self, forKey: .voxWarmupPatches) ?? voxWarmupPatches
        voxMaxTokens = try container.decodeIfPresent(Int.self, forKey: .voxMaxTokens) ?? voxMaxTokens
        voxVoiceDesignEnabled = try container.decodeIfPresent(Bool.self, forKey: .voxVoiceDesignEnabled) ?? voxVoiceDesignEnabled
        voxVoiceDesign = try container.decodeIfPresent(String.self, forKey: .voxVoiceDesign) ?? voxVoiceDesign
        voiceRefPath = try container.decodeIfPresent(String.self, forKey: .voiceRefPath) ?? voiceRefPath
        voiceRefTextPath = try container.decodeIfPresent(String.self, forKey: .voiceRefTextPath) ?? voiceRefTextPath
        voiceRefSource = try container.decodeIfPresent(String.self, forKey: .voiceRefSource) ?? voiceRefSource
        voiceRefSourceName = try container.decodeIfPresent(String.self, forKey: .voiceRefSourceName) ?? voiceRefSourceName
        voiceRefUpdatedAt = try container.decodeIfPresent(Double.self, forKey: .voiceRefUpdatedAt) ?? voiceRefUpdatedAt
        voiceProfiles = try container.decodeIfPresent([VoiceProfile].self, forKey: .voiceProfiles) ?? voiceProfiles
        activeVoiceProfileID = try container.decodeIfPresent(UUID.self, forKey: .activeVoiceProfileID) ?? activeVoiceProfileID
        voiceProfilesMigrated = try container.decodeIfPresent(Bool.self, forKey: .voiceProfilesMigrated) ?? false
        outputFolder = try container.decodeIfPresent(String.self, forKey: .outputFolder) ?? outputFolder
        libraryPath = try container.decodeIfPresent(String.self, forKey: .libraryPath) ?? libraryPath
        stylePresetID = try container.decodeIfPresent(String.self, forKey: .stylePresetID) ?? stylePresetID
        channelName = try container.decodeIfPresent(String.self, forKey: .channelName) ?? channelName
        safeZoneInset = try container.decodeIfPresent(Double.self, forKey: .safeZoneInset) ?? safeZoneInset
        bgmPath = try container.decodeIfPresent(String.self, forKey: .bgmPath) ?? bgmPath
        bgmVolumeDB = try container.decodeIfPresent(Double.self, forKey: .bgmVolumeDB) ?? bgmVolumeDB
        bgmDucking = try container.decodeIfPresent(Bool.self, forKey: .bgmDucking) ?? bgmDucking
        useIntroOutro = try container.decodeIfPresent(Bool.self, forKey: .useIntroOutro) ?? useIntroOutro
        introPathLandscape = try container.decodeIfPresent(String.self, forKey: .introPathLandscape) ?? introPathLandscape
        outroPathLandscape = try container.decodeIfPresent(String.self, forKey: .outroPathLandscape) ?? outroPathLandscape
        introPathPortrait = try container.decodeIfPresent(String.self, forKey: .introPathPortrait) ?? introPathPortrait
        outroPathPortrait = try container.decodeIfPresent(String.self, forKey: .outroPathPortrait) ?? outroPathPortrait
        autoDownloadMedia = try container.decodeIfPresent(Bool.self, forKey: .autoDownloadMedia) ?? autoDownloadMedia
        includeProductVideo = try container.decodeIfPresent(Bool.self, forKey: .includeProductVideo) ?? includeProductVideo
        skipLowResolution = try container.decodeIfPresent(Bool.self, forKey: .skipLowResolution) ?? skipLowResolution
        ttsFallbackEnabled = try container.decodeIfPresent(Bool.self, forKey: .ttsFallbackEnabled) ?? ttsFallbackEnabled
        ttsNormalizationEnabled = try container.decodeIfPresent(Bool.self, forKey: .ttsNormalizationEnabled) ?? ttsNormalizationEnabled
        ttsDollarSpoken = try container.decodeIfPresent(String.self, forKey: .ttsDollarSpoken) ?? ttsDollarSpoken
        ttsWonSpoken = try container.decodeIfPresent(String.self, forKey: .ttsWonSpoken) ?? ttsWonSpoken
        ttsEuroSpoken = try container.decodeIfPresent(String.self, forKey: .ttsEuroSpoken) ?? ttsEuroSpoken
        ttsReadDimensions = try container.decodeIfPresent(Bool.self, forKey: .ttsReadDimensions) ?? ttsReadDimensions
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
        reconcileVoiceProfiles()
    }

    /// Adopts the pre-library `ref.wav` as the first profile exactly once and
    /// keeps `activeVoiceProfileID` pointing at a profile that still exists.
    mutating func reconcileVoiceProfiles() {
        if !voiceProfilesMigrated {
            voiceProfilesMigrated = true
            if voiceProfiles.isEmpty,
               FileManager.default.fileExists(atPath: voiceRefPath) {
                let profile = VoiceProfile(
                    id: VoiceProfile.legacyReferenceID,
                    name: L10n.string("settings.voice.profile.defaultName", language: language),
                    refAudioPath: voiceRefPath,
                    refTextPath: voiceRefTextPath,
                    speed: ttsSpeed,
                    isFallback: true,
                    source: voiceRefSource,
                    sourceName: voiceRefSourceName,
                    updatedAt: voiceRefUpdatedAt
                )
                voiceProfiles = [profile]
                activeVoiceProfileID = profile.id
            }
        }
        if activeVoiceProfileID == nil
            || !voiceProfiles.contains(where: { $0.id == activeVoiceProfileID }) {
            activeVoiceProfileID = voiceProfiles.first?.id
        }
    }

    var activeVoiceProfile: VoiceProfile? {
        guard let activeVoiceProfileID else { return voiceProfiles.first }
        return voiceProfiles.first { $0.id == activeVoiceProfileID }
    }

    /// Resolves a project's selection. A missing/unknown ID falls back to the
    /// app-wide active voice so an old project never loses its narration.
    func voiceProfile(id: UUID?) -> VoiceProfile? {
        guard let id else { return activeVoiceProfile }
        return voiceProfiles.first { $0.id == id } ?? activeVoiceProfile
    }

    static func load() -> AppSettings {
        var settings = AppSettings()
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        }
        settings.reconcileVoiceProfiles()
        return settings
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }
}

// MARK: - SettingsStore

@MainActor
final class SettingsStore: ObservableObject {
    /// One instance for the whole app so every window sees the same settings.
    static let shared = SettingsStore()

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
