import Foundation

// MARK: - ScriptProgress

/// Honest, live progress for "Generate script".
///
/// The OpenAI-compatible endpoint is used without streaming, so there is no
/// token-level progress to show. Instead of a decorative spinner this type
/// reports the real pipeline stage (prepare → request → review → repair →
/// build) and combines it with a time-based estimate. The estimated fraction
/// never passes 95 % until the draft actually arrives.
struct ScriptProgress: Equatable {
    enum Stage: Equatable {
        case preparing
        case requesting(attempt: Int)
        case reviewing
        case repairing(issues: Int)
        case building
        case finished(sceneCount: Int)
    }

    var stage: Stage
    var startedAt: Date
    var modelName: String
    var productName: String
    /// 0-based position of the product in a roundup (single products are 0/1).
    var productIndex: Int
    var productCount: Int
    /// Facts from the AI summary that the draft is built from.
    var summaryBeats: [String]
    var expectedSeconds: Double
    /// False on the first run for this model, when the estimate is a default.
    var hasMeasuredTiming: Bool
    var usedAI: Bool
    /// Whether the quality gate actually sent a repair request. Used to keep
    /// the checklist honest instead of marking "repair" as done when it never
    /// ran.
    var didRepair: Bool

    init(
        productName: String,
        productIndex: Int,
        productCount: Int,
        summaryBeats: [String],
        modelName: String,
        expectedSeconds: Double,
        hasMeasuredTiming: Bool,
        usedAI: Bool,
        startedAt: Date = Date()
    ) {
        self.stage = .preparing
        self.startedAt = startedAt
        self.productName = productName
        self.productIndex = productIndex
        self.productCount = productCount
        self.summaryBeats = summaryBeats
        self.modelName = modelName
        self.expectedSeconds = max(expectedSeconds, 3)
        self.hasMeasuredTiming = hasMeasuredTiming
        self.usedAI = usedAI
        self.didRepair = false
    }

    // MARK: Stage transitions

    mutating func beginRequest(attempt: Int) {
        stage = .requesting(attempt: max(attempt, 1))
    }

    mutating func beginReview() {
        stage = .reviewing
    }

    mutating func beginRepair(issues: Int) {
        didRepair = true
        stage = .repairing(issues: issues)
    }

    mutating func beginBuilding() {
        stage = .building
    }

    mutating func finish(sceneCount: Int) {
        stage = .finished(sceneCount: sceneCount)
    }

    /// Starts the clock for the next product in a roundup.
    mutating func nextProduct(name: String, index: Int, beats: [String]) {
        productIndex = index
        productName = name
        summaryBeats = beats
        startedAt = Date()
        stage = .preparing
        didRepair = false
    }

    // MARK: Derived values

    var isRoundup: Bool { productCount > 1 }

    /// True once the draft exists and the scenes are (about to be) applied.
    var isFinished: Bool {
        if case .finished = stage { return true }
        return false
    }

    /// 0…0.95 estimate, 1 only after the draft is applied.
    func fraction(at now: Date) -> Double {
        let perProduct: Double
        switch stage {
        case .finished:
            perProduct = 1
        default:
            perProduct = min(0.95, max(stageFloor, timeFraction(at: now)))
        }
        let count = Double(max(productCount, 1))
        let overall = (Double(productIndex) + perProduct) / count
        return min(isFinished ? 1 : 0.95, overall)
    }

    /// How far the current stage alone claims to be. Request attempts are the
    /// only stage that can legitimately take long, so they carry the bulk.
    private var stageFloor: Double {
        switch stage {
        case .preparing: return 0.04
        case .requesting(let attempt): return attempt <= 1 ? 0.12 : 0.45
        case .reviewing: return 0.62
        case .repairing: return 0.68
        case .building: return 0.88
        case .finished: return 1
        }
    }

    private func timeFraction(at now: Date) -> Double {
        let elapsed = max(now.timeIntervalSince(startedAt), 0)
        return min(0.9, elapsed / expectedSeconds * 0.9)
    }

    func elapsed(at now: Date) -> TimeInterval {
        max(now.timeIntervalSince(startedAt), 0)
    }

    /// Remaining seconds, clamped so it never shows a negative or silly zero.
    func remainingSeconds(at now: Date) -> Int {
        let remaining = expectedSeconds - elapsed(at: now)
        return Int(max(remaining, 2).rounded())
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var productLabel: String {
        guard isRoundup else { return productName }
        return "\(productIndex + 1)/\(productCount) · \(productName)"
    }
}

// MARK: - ScriptTimingStore

/// Remembers how long the last successful generation took for each model, so
/// the second run can show a real ETA instead of a guess. Values are stored in
/// `UserDefaults` only; no network call is involved.
enum ScriptTimingStore {
    private static let key = "gadgetcut.scriptTiming.v1"
    /// Rough first-run guess for a single product request. Deliberately
    /// labelled as an estimate in the UI.
    static let fallbackSeconds: Double = 25

    static func expectedSeconds(for model: String, defaults: UserDefaults = .standard) -> (seconds: Double, measured: Bool) {
        let table = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        if let seconds = table[normalize(model)], seconds > 0 {
            return (min(max(seconds, 3), 240), true)
        }
        return (fallbackSeconds, false)
    }

    static func record(seconds: Double, for model: String, defaults: UserDefaults = .standard) {
        guard seconds.isFinite, seconds > 0 else { return }
        var table = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        table[normalize(model)] = min(max(seconds, 3), 240)
        defaults.set(table, forKey: key)
    }

    private static func normalize(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "default" : trimmed
    }
}
