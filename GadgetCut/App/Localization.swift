import Foundation

// MARK: - Language

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case system
    case en
    case ko

    var id: String { rawValue }

    var resolvedCode: String {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("ko") ? "ko" : "en"
        case .en, .ko:
            return rawValue
        }
    }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .en: return "English"
        case .ko: return "한국어"
        }
    }
}

// MARK: - L10n

enum L10n {
    /// Loads a key from the requested language bundle, falling back to English.
    /// Keep every user-facing string in `Resources/{en,ko}.lproj/Localizable.strings`.
    static func string(_ key: String, language: AppLanguage) -> String {
        // Callers use "" as "no message" (e.g. the export HUD during its
        // fade-out). An empty key is not a localization bug.
        guard !key.isEmpty else { return "" }
        let code = language.resolvedCode
        if let value = lookup(key, code: code) {
            return value
        }
        if code != "en", let fallback = lookup(key, code: "en") {
            return fallback
        }
        assertionFailure("Missing localization key: \(key)")
        return key
    }

    static func hasKey(_ key: String, code: String) -> Bool {
        lookup(key, code: code) != nil
    }

    private static let cacheLock = NSLock()
    private static var bundleCache: [String: Bundle] = [:]
    private static var stringCache: [String: String] = [:]

    private static func lookup(_ key: String, code: String) -> String? {
        let cacheKey = "\(code)\u{0}\(key)"
        cacheLock.lock()
        if let cached = stringCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        let bundle: Bundle?
        if let cached = bundleCache[code] {
            bundle = cached
        } else if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
                  let loaded = Bundle(path: path) {
            bundleCache[code] = loaded
            bundle = loaded
        } else {
            bundle = nil
        }
        cacheLock.unlock()

        guard let bundle else { return nil }
        let value = bundle.localizedString(forKey: key, value: nil, table: nil)
        guard value != key else { return nil }
        cacheLock.lock()
        stringCache[cacheKey] = value
        cacheLock.unlock()
        return value
    }
}

extension String {
    func localized(_ language: AppLanguage) -> String {
        L10n.string(self, language: language)
    }

    /// True when the text contains a Hangul syllable. Used to keep Korean-only
    /// helpers (pronunciation dictionary) away from other languages.
    var containsHangul: Bool {
        unicodeScalars.contains { scalar in
            (0xAC00...0xD7A3).contains(scalar.value) || (0x1100...0x11FF).contains(scalar.value)
        }
    }
}

// MARK: - Error codes

enum ErrorCategory: String {
    case input = "INPUT"
    case net = "NET"
    case store = "STORE"
    case cache = "CACHE"
    case render = "RENDER"
    case asset = "ASSET"
    case audio = "AUDIO"
    case model = "MODEL"
    case perm = "PERM"

    var codeNumber: Int {
        switch self {
        case .input: return 1
        case .net: return 2
        case .store: return 3
        case .cache: return 4
        case .render: return 5
        case .asset: return 6
        case .audio: return 7
        case .model: return 8
        case .perm: return 9
        }
    }
}

struct AppError: LocalizedError, Identifiable, Equatable {
    let id = UUID()
    let category: ErrorCategory
    let number: Int
    let messageKey: String
    let detail: String
    /// Import bridges use their own documented code prefix (for example
    /// `E-IMP-PLAN-0001`) while keeping the shared `AppError` surface.
    let overrideCode: String?

    static func == (lhs: AppError, rhs: AppError) -> Bool {
        lhs.category == rhs.category
            && lhs.number == rhs.number
            && lhs.messageKey == rhs.messageKey
            && lhs.detail == rhs.detail
            && lhs.overrideCode == rhs.overrideCode
    }

    var code: String {
        overrideCode ?? String(format: "E-MAC-%@-%04d", category.rawValue, number)
    }

    var errorDescription: String? { code }

    init(
        _ category: ErrorCategory,
        _ number: Int,
        messageKey: String,
        detail: String = "",
        code: String? = nil
    ) {
        self.category = category
        self.number = number
        self.messageKey = messageKey
        self.detail = detail
        self.overrideCode = code
    }

    static func shortsPlanInvalid(detail: String) -> AppError {
        AppError(
            .input,
            1,
            messageKey: "error.imp.plan.invalid",
            detail: detail,
            code: "E-IMP-PLAN-0001"
        )
    }

    static func shortsPlanEmpty(detail: String) -> AppError {
        AppError(
            .input,
            2,
            messageKey: "error.imp.plan.empty",
            detail: detail,
            code: "E-IMP-PLAN-0002"
        )
    }

    static let invalidPick = AppError(.input, 1, messageKey: "error.input.pick", detail: "Pick JSON v2 schema validation failed")
    static let mediaDownload = AppError(.asset, 1, messageKey: "error.asset.download")
    static let ttsModelMissing = AppError(.model, 1, messageKey: "error.model.tts")
    static let ttsFailed = AppError(.audio, 1, messageKey: "error.audio.tts")
    static let llmFailed = AppError(.net, 1, messageKey: "error.net.llm")
    static let scriptInvalid = AppError(.net, 2, messageKey: "error.net.script")
    static let exportFailed = AppError(.render, 1, messageKey: "error.render.export")
    static let projectStore = AppError(.store, 1, messageKey: "error.store.project")
    static let permission = AppError(.perm, 1, messageKey: "error.perm.access")
}

// MARK: - ByteSizeText

/// ByteCountFormatter is expensive to construct and panels refresh on a
/// timer. One locked formatter serves both the download panel and previews.
enum ByteSizeText {
    private static let lock = NSLock()
    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    static func string(_ bytes: Int64) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(fromByteCount: bytes)
    }
}
