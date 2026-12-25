import Foundation
import CoreGraphics

// MARK: - Aspect

enum Aspect: String, Codable, CaseIterable, Identifiable {
    case landscape = "169"
    case portrait = "916"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .landscape: return "16:9"
        case .portrait: return "9:16"
        }
    }

    var pixelSize: CGSize {
        switch self {
        case .landscape: return CGSize(width: 1920, height: 1080)
        case .portrait: return CGSize(width: 1080, height: 1920)
        }
    }

    var previewSize: CGSize {
        switch self {
        case .landscape: return CGSize(width: 960, height: 540)
        case .portrait: return CGSize(width: 540, height: 960)
        }
    }

    var defaultSubtitlePosition: SubtitlePosition {
        switch self {
        case .landscape: return SubtitlePosition(x: 0.5, y: 0.84)
        case .portrait: return SubtitlePosition(x: 0.5, y: 0.76)
        }
    }

    var defaultFontSize: Double {
        switch self {
        case .landscape: return 58
        case .portrait: return 64
        }
    }

    var safeZone: CGRect { safeZone(inset: 0.06) }

    /// Safe-zone guide for the current canvas inset. The settings slider
    /// (2–12 %) moves this guide; portrait keeps extra room at the top and
    /// bottom for platform UI on top of the same inset.
    func safeZone(inset: Double) -> CGRect {
        let value = min(max(inset, 0.02), 0.12)
        switch self {
        case .landscape:
            return CGRect(x: value, y: value, width: 1 - 2 * value, height: 1 - 2 * value)
        case .portrait:
            let x = value + 0.01
            let y = value + 0.04
            return CGRect(x: x, y: y, width: 1 - 2 * x, height: 1 - 2 * y)
        }
    }
}

// MARK: - Export aspect

/// What the user asked to render. `.current` follows the preview aspect so the
/// common case (export what you see) is one click, while `.both` keeps the
/// original 16:9 + 9:16 batch behavior available.
enum ExportAspectChoice: String, Codable, CaseIterable, Identifiable, Hashable {
    case current
    case landscape
    case portrait
    case both

    var id: String { rawValue }

    var localizationKey: String { "export.aspect.\(rawValue)" }

    func aspects(current: Aspect) -> [Aspect] {
        switch self {
        case .current: return [current]
        case .landscape: return [.landscape]
        case .portrait: return [.portrait]
        case .both: return Aspect.allCases
        }
    }
}

// MARK: - Subtitle

struct SubtitlePosition: Codable, Equatable {
    var x: Double
    var y: Double

    func clamped() -> SubtitlePosition {
        SubtitlePosition(x: min(max(x, 0.08), 0.92), y: min(max(y, 0.12), 0.94))
    }
}

// MARK: - Video overlay

/// Graphics drawn on top of the video, separate from the subtitle block.
/// `.minimal` is the original title/price treatment; `.banner` follows the
/// ranking-list layout used by gadget channels.
enum OverlayStyle: String, Codable, CaseIterable, Identifiable {
    case minimal
    case banner

    var id: String { rawValue }

    var localizationKey: String { "overlay.style.\(rawValue)" }
}

struct OverlaySettings: Codable, Equatable {
    var style: OverlayStyle = .minimal
    var showsRank: Bool = true
    var showsPrice: Bool = true
    /// `{price}` is replaced with the product price at render time. An empty
    /// string hides the price strip.
    var priceTemplate: String = "{price}"
    var showsCallouts: Bool = true
    var showsCounter: Bool = true

    static let minimalDefault = OverlaySettings()

    static let bannerDefault = OverlaySettings(
        style: .banner,
        showsRank: true,
        showsPrice: true,
        priceTemplate: "{price}",
        showsCallouts: true,
        showsCounter: false
    )

    /// Resolves the editable price line. `{price}` is the only token; a
    /// template without it is drawn verbatim. Empty or missing prices hide
    /// the strip instead of drawing an em dash.
    func priceLine(for price: String) -> String? {
        let resolved = price.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !resolved.isEmpty, resolved != "—" else { return nil }
        let template = priceTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !template.isEmpty else { return nil }
        guard template.contains("{price}") else { return template }
        return template.replacingOccurrences(of: "{price}", with: resolved)
    }
}

struct SubtitleStyle: Codable, Equatable {
    var presetID: String = StylePreset.pricePunch.id
    var fontName: String = "SF Pro Display"
    var fontSize: Double = 58
    var fontWeight: Int = 9
    var outlineWidth: Double = 6
    var outlineGap: Double = 4
    var shadowRadius: Double = 8
    var shadowOpacity: Double = 0.55
    var maxWidthRatio: Double = 0.80
    var lineHeight: Double = 1.12
    var fillHex: String = "#FFFFFF"
    var keywordHex: String = "#FFD60A"
    var backgroundOpacity: Double = 0
    var alignment: String = "center"

    static func preset(_ id: String, aspect: Aspect) -> SubtitleStyle {
        var style = SubtitleStyle()
        style.presetID = id
        style.fontSize = aspect.defaultFontSize
        switch id {
        case StylePreset.informative.id:
            style.outlineWidth = 4
            style.outlineGap = 4
            style.shadowRadius = 6
            style.maxWidthRatio = 0.78
        case StylePreset.shortPunch.id:
            style.outlineWidth = 8
            style.outlineGap = 5
            style.maxWidthRatio = 0.84
            style.fontSize = aspect == .portrait ? 72 : 62
        case StylePreset.directWay.id:
            // Long, calm information captions. The keyword keeps the fill
            // color so the sentence reads as one block, like the reference.
            style.outlineWidth = 7
            style.outlineGap = 3
            style.shadowRadius = 10
            style.shadowOpacity = 0.6
            style.maxWidthRatio = 0.95
            style.keywordHex = "#FFFFFF"
            style.fontSize = aspect == .portrait ? 46 : 40
        default:
            style.outlineWidth = 6
            style.outlineGap = 4
            style.shadowRadius = 8
        }
        return style
    }
}

struct SubtitleSettings: Codable, Equatable {
    var styles: [Aspect: SubtitleStyle] = [
        .landscape: .preset(StylePreset.pricePunch.id, aspect: .landscape),
        .portrait: .preset(StylePreset.pricePunch.id, aspect: .portrait)
    ]
    var positions: [Aspect: SubtitlePosition] = [
        .landscape: Aspect.landscape.defaultSubtitlePosition,
        .portrait: Aspect.portrait.defaultSubtitlePosition
    ]
    /// Shows one short chunk at a time instead of the whole scene sentence.
    var wordByWord: Bool = false
    /// 1...3 words per chunk. Only used when `wordByWord` is on.
    var wordsPerCaption: Int = 1

    init() {}

    private enum CodingKeys: String, CodingKey {
        case styles, positions, wordByWord, wordsPerCaption
    }

    /// Older projects do not contain the word-caption keys. Decode them with
    /// defaults instead of failing the whole autosave restore.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        styles = try container.decodeIfPresent([Aspect: SubtitleStyle].self, forKey: .styles) ?? [
            .landscape: .preset(StylePreset.pricePunch.id, aspect: .landscape),
            .portrait: .preset(StylePreset.pricePunch.id, aspect: .portrait)
        ]
        positions = try container.decodeIfPresent([Aspect: SubtitlePosition].self, forKey: .positions) ?? [
            .landscape: Aspect.landscape.defaultSubtitlePosition,
            .portrait: Aspect.portrait.defaultSubtitlePosition
        ]
        wordByWord = try container.decodeIfPresent(Bool.self, forKey: .wordByWord) ?? false
        wordsPerCaption = min(max(
            try container.decodeIfPresent(Int.self, forKey: .wordsPerCaption) ?? 1,
            1
        ), 3)
    }

    func style(for aspect: Aspect) -> SubtitleStyle {
        styles[aspect] ?? .preset(StylePreset.pricePunch.id, aspect: aspect)
    }

    func position(for aspect: Aspect) -> SubtitlePosition {
        positions[aspect] ?? aspect.defaultSubtitlePosition
    }

    mutating func setStyle(_ style: SubtitleStyle, for aspect: Aspect) {
        styles[aspect] = style
    }

    mutating func setPosition(_ position: SubtitlePosition, for aspect: Aspect) {
        positions[aspect] = position.clamped()
    }
}

struct StylePreset: Identifiable, Equatable {
    let id: String
    let nameKey: String
    let detailKey: String
    let sampleKey: String
    /// The overlay package that belongs with this caption style.
    var defaultOverlay: OverlayStyle = .minimal

    static let pricePunch = StylePreset(
        id: "price-punch",
        nameKey: "preset.pricePunch.name",
        detailKey: "preset.pricePunch.detail",
        sampleKey: "preset.pricePunch.sample"
    )
    static let informative = StylePreset(
        id: "informative",
        nameKey: "preset.informative.name",
        detailKey: "preset.informative.detail",
        sampleKey: "preset.informative.sample"
    )
    static let shortPunch = StylePreset(
        id: "short-punch",
        nameKey: "preset.shortPunch.name",
        detailKey: "preset.shortPunch.detail",
        sampleKey: "preset.shortPunch.sample"
    )
    static let directWay = StylePreset(
        id: "direct-way",
        nameKey: "preset.directWay.name",
        detailKey: "preset.directWay.detail",
        sampleKey: "preset.directWay.sample",
        defaultOverlay: .banner
    )

    static let all: [StylePreset] = [.pricePunch, .informative, .shortPunch, .directWay]

    static func named(_ id: String) -> StylePreset {
        all.first { $0.id == id } ?? .pricePunch
    }
}

// MARK: - Pick JSON v2

struct PickPayload: Codable, Equatable {
    var v: Int?
    var url: String?
    var originalUrl: String?
    var affiliateUrl: String?
    var marketplace: String?
    var title: String?
    var brand: String?
    var priceText: String?
    var currency: String?
    var images: [String]
    var features: [String]
    var videos: [String]
    var description: String?
    /// Marketplace-generated summary bullets (AliExpress "AI 상품 요약").
    /// Kept raw on purpose: the narration layer filters price/promo lines and
    /// re-words them, so the original text stays available for inspection.
    var aiSummary: [String]
    var hasVideoTag: Bool?
    var rating: String?
    var error: String?

    enum CodingKeys: String, CodingKey {
        case v, url, originalUrl, affiliateUrl, marketplace, title, brand
        case priceText, price, currency, images, features, videos, description
        case aiSummary, aiSummarySnake = "ai_summary", summary
        case hasVideoTag, rating, error
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        v = try? container.decodeIfPresent(Int.self, forKey: .v)
        if v == nil, let stringValue = try? container.decodeIfPresent(String.self, forKey: .v) {
            v = Int(stringValue)
        }
        url = try? container.decodeIfPresent(String.self, forKey: .url)
        originalUrl = try? container.decodeIfPresent(String.self, forKey: .originalUrl)
        affiliateUrl = try? container.decodeIfPresent(String.self, forKey: .affiliateUrl)
        marketplace = try? container.decodeIfPresent(String.self, forKey: .marketplace)
        title = try? container.decodeIfPresent(String.self, forKey: .title)
        brand = try? container.decodeIfPresent(String.self, forKey: .brand)
        priceText = (try? container.decodeIfPresent(String.self, forKey: .priceText))
            ?? (try? container.decodeIfPresent(String.self, forKey: .price))
        currency = try? container.decodeIfPresent(String.self, forKey: .currency)
        images = (try? container.decodeIfPresent([String].self, forKey: .images)) ?? []
        features = (try? container.decodeIfPresent([String].self, forKey: .features)) ?? []
        videos = (try? container.decodeIfPresent([String].self, forKey: .videos)) ?? []
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        aiSummary = PickPayload.decodeSummary(from: container)
        hasVideoTag = try? container.decodeIfPresent(Bool.self, forKey: .hasVideoTag)
        rating = try? container.decodeIfPresent(String.self, forKey: .rating)
        error = try? container.decodeIfPresent(String.self, forKey: .error)
    }

    /// The producer is not settled yet, so accept `aiSummary`, `ai_summary`
    /// and `summary`, as either an array of strings or one newline-separated
    /// string. Missing or unreadable input yields an empty array (v2 payloads
    /// keep importing exactly as before).
    private static func decodeSummary(from container: KeyedDecodingContainer<CodingKeys>) -> [String] {
        let keys: [CodingKeys] = [.aiSummary, .aiSummarySnake, .summary]
        for key in keys {
            if let list = try? container.decodeIfPresent([String].self, forKey: key) {
                let normalized = normalizeSummary(list)
                if !normalized.isEmpty { return normalized }
            }
            if let text = try? container.decodeIfPresent(String.self, forKey: key) {
                let normalized = normalizeSummary(text.components(separatedBy: .newlines))
                if !normalized.isEmpty { return normalized }
            }
        }
        return []
    }

    /// Trims list markers, drops blanks, de-duplicates and caps each bullet at
    /// 200 characters. Content filtering (price, promo, hype) belongs to the
    /// narration layer.
    static func normalizeSummary(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let lines = item
                .replacingOccurrences(of: "\r\n", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: true)
            for line in lines {
                let trimmed = String(line)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(
                        of: #"^\s*(?:[-•*–]\s+|\d{1,2}[.)]\s+)"#,
                        with: "",
                        options: .regularExpression
                    )
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let capped = String(trimmed.prefix(200))
                guard seen.insert(capped.lowercased()).inserted else { continue }
                result.append(capped)
            }
        }
        return result
    }

    init(v: Int? = 2, url: String? = nil, marketplace: String? = nil, title: String?, brand: String? = nil,
         priceText: String? = nil, currency: String? = nil, images: [String] = [], features: [String] = [],
         videos: [String] = [], description: String? = nil, aiSummary: [String] = [],
         hasVideoTag: Bool? = nil, rating: String? = nil) {
        self.v = v
        self.url = url
        self.marketplace = marketplace
        self.title = title
        self.brand = brand
        self.priceText = priceText
        self.currency = currency
        self.images = images
        self.features = features
        self.videos = videos
        self.description = description
        self.aiSummary = aiSummary
        self.hasVideoTag = hasVideoTag
        self.rating = rating
    }

    /// The product page this pickup points at. The JSON carries both `url`
    /// (short hop or marketplace redirect) and `originalUrl` (canonical page),
    /// and every link the app shows or exports uses the canonical one.
    /// `url` is only a fallback for payloads written before `originalUrl`.
    var productLink: String? {
        [originalUrl, url]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
            .first
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(v, forKey: .v)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(originalUrl, forKey: .originalUrl)
        try container.encodeIfPresent(affiliateUrl, forKey: .affiliateUrl)
        try container.encodeIfPresent(marketplace, forKey: .marketplace)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(brand, forKey: .brand)
        try container.encodeIfPresent(priceText, forKey: .priceText)
        try container.encodeIfPresent(currency, forKey: .currency)
        try container.encode(images, forKey: .images)
        try container.encode(features, forKey: .features)
        try container.encode(videos, forKey: .videos)
        try container.encodeIfPresent(description, forKey: .description)
        if !aiSummary.isEmpty { try container.encode(aiSummary, forKey: .aiSummary) }
        try container.encodeIfPresent(hasVideoTag, forKey: .hasVideoTag)
        try container.encodeIfPresent(rating, forKey: .rating)
        try container.encodeIfPresent(error, forKey: .error)
    }

    var resolvedTitle: String { title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Untitled product" }
    var resolvedMarketplace: String { marketplace?.uppercased().nonEmpty ?? "PICK" }
    var resolvedPrice: String { priceText?.nonEmpty ?? "—" }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Media

enum MediaKind: String, Codable {
    case image
    case video
}

enum MediaStatus: String, Codable {
    case pending
    case downloading
    case ready
    case failed
}

struct MediaAsset: Identifiable, Codable, Equatable {
    var id = UUID()
    var remoteURL: String?
    var localPath: String?
    var kind: MediaKind
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var duration: Double = 0
    var status: MediaStatus = .pending
    var isSelected: Bool = true
    var isLowResolution: Bool = false
    var suspectedWrongProduct: Bool = false
    var fileName: String = ""

    var fileURL: URL? {
        guard let localPath else { return nil }
        return URL(fileURLWithPath: localPath)
    }

    var displayName: String {
        if !fileName.isEmpty { return fileName }
        guard let remoteURL, let url = URL(string: remoteURL) else { return kind == .video ? "video.mp4" : "image.jpg" }
        return url.lastPathComponent
    }

    var dimensionsText: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "—" }
        return "\(pixelWidth)×\(pixelHeight)"
    }

    var durationText: String {
        guard duration > 0 else { return "" }
        let total = Int(duration.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Product

struct Product: Identifiable, Codable, Equatable {
    var id = UUID()
    var source: PickPayload
    var media: [MediaAsset]

    /// Selection lives on each `MediaAsset` (`isSelected`), so this stays derived
    /// and can never drift from what the import and media browsers show.
    var selectedImageIDs: [UUID] {
        media.filter { $0.kind == .image && $0.isSelected }.map(\.id)
    }

    var selectedImages: [MediaAsset] {
        media.filter { $0.kind == .image && $0.isSelected }
    }

    var selectedVideos: [MediaAsset] {
        media.filter { $0.kind == .video && $0.isSelected }
    }

    var primaryImage: MediaAsset? {
        selectedImages.first { $0.status == .ready }
            ?? selectedImages.first
            ?? media.first { $0.kind == .image }
    }

    var lowResolutionCount: Int {
        media.filter { $0.kind == .image && $0.isLowResolution }.count
    }
}

// MARK: - Scene

enum SceneKind: String, Codable, CaseIterable, Identifiable {
    case hook
    case feature
    case price
    case cta
    case intro
    case outro

    var id: String { rawValue }

    var localizationKey: String { "scene.kind.\(rawValue)" }

    var badgeColorHex: String {
        switch self {
        case .hook: return "#6D5EF8"
        case .feature: return "#22D3EE"
        case .price: return "#FFD60A"
        case .cta: return "#30D158"
        case .intro, .outro: return "#A1A1AA"
        }
    }
}

/// Editorial position inside the shopping template. `SceneKind` stays small
/// because it drives behaviour (media, badges, export); the role describes the
/// narrative beat, so a proof beat can reuse the feature layout without adding
/// a new render path.
enum SceneRole: String, Codable, CaseIterable, Identifiable {
    case hook
    case feature
    case proof
    case price
    case cta
    case intro
    case outro

    var id: String { rawValue }
    var localizationKey: String { "scene.role.\(rawValue)" }

    var badgeColorHex: String {
        switch self {
        case .hook: return "#6D5EF8"
        case .feature: return "#22D3EE"
        case .proof: return "#0A84FF"
        case .price: return "#FFD60A"
        case .cta: return "#30D158"
        case .intro, .outro: return "#A1A1AA"
        }
    }
}

/// Hook and CTA alternatives for a shopping script. The selected pair is what
/// the preview shows; the full matrix is only rendered when the user asks for
/// it, so a normal export still costs one render.
struct VariantSet: Codable, Equatable {
    var hooks: [String] = []
    var ctas: [String] = []
    var selectedHook: Int = 0
    var selectedCTA: Int = 0
    var exportAllCombinations: Bool = false

    var hasVariants: Bool { hooks.count > 1 || ctas.count > 1 }

    var selectedHookText: String? {
        guard hooks.indices.contains(selectedHook) else { return hooks.first }
        return hooks[selectedHook]
    }

    var selectedCTAText: String? {
        guard ctas.indices.contains(selectedCTA) else { return ctas.first }
        return ctas[selectedCTA]
    }

    /// `H1C2`, one-based so filenames and the UI match what people count.
    func label(hookIndex: Int, ctaIndex: Int) -> String {
        "H\(hookIndex + 1)C\(ctaIndex + 1)"
    }

    var combinations: [(hook: Int, cta: Int)] {
        let hookCount = max(hooks.count, 1)
        let ctaCount = max(ctas.count, 1)
        return (0..<hookCount).flatMap { hook in
            (0..<ctaCount).map { cta in (hook, cta) }
        }
    }
}

struct VariantCombination: Identifiable, Equatable {
    var hookIndex: Int
    var ctaIndex: Int
    var label: String

    var id: String { label }
}

/// Information-heavy layouts that replace the plain subtitle/banner pass.
/// Optional on `Scene` so projects written before this feature keep decoding
/// and rendering exactly as before.
enum SceneLayout: String, Codable, CaseIterable, Identifiable {
    case specCard
    case comparison
    case statHighlight
    case topHook

    var id: String { rawValue }
    var localizationKey: String { "layout.\(rawValue)" }
    var hintKey: String { "layout.hint.\(rawValue)" }

    /// Layouts that read their content from a feature list rather than the
    /// scene line. Compose uses this to show the right hint.
    var usesFeatures: Bool {
        switch self {
        case .specCard, .comparison: return true
        case .statHighlight, .topHook: return false
        }
    }
}

enum MotionKind: String, Codable, CaseIterable, Identifiable {
    case none
    case kenBurns
    case punchIn

    var id: String { rawValue }
    var localizationKey: String { "motion.\(rawValue)" }
}

enum TransitionKind: String, Codable, CaseIterable, Identifiable {
    case cut
    case crossDissolve
    case fade

    var id: String { rawValue }
    var localizationKey: String { "transition.\(rawValue)" }
    var duration: Double {
        switch self {
        case .cut: return 0
        case .crossDissolve: return 0.25
        case .fade: return 0.30
        }
    }
}

struct Scene: Identifiable, Codable, Equatable {
    var id = UUID()
    var productID: UUID?
    var kind: SceneKind
    /// Spoken narration. This is what TTS reads; it may run to ~140
    /// characters so the sentence stays natural.
    var text: String
    /// Screen caption. Optional so older projects decode; when nil the caption
    /// is the narration itself (old scenes were capped at 80 characters).
    var subtitle: String? = nil
    var keyword: String?
    var mediaID: UUID?
    /// Offset into a video source in seconds. Optional so older project files
    /// (written before trim support) still decode.
    var mediaStart: Double?
    /// Hero card size multiplier. Optional for the same backward-compatibility
    /// reason as `mediaStart`; 1.0 is the original layout.
    var imageScale: Double?
    /// When true the scene's image/video covers the whole frame behind the
    /// title and caption instead of sitting in a floating card. Optional so
    /// older projects keep decoding and render as cards.
    var fillsFrame: Bool?
    /// Narration before it was translated. Kept so a dubbing pass can be
    /// undone without regenerating the script.
    var originalText: String?
    /// Shopping-template beat. Optional so older projects keep decoding; when
    /// absent the beat is derived from `kind`.
    var role: SceneRole?
    /// Draws an information layout (spec card, comparison, statistic, top
    /// hook) instead of the plain subtitle pass. Optional for the same
    /// backward-compatibility reason as `role`.
    var layout: SceneLayout?
    var duration: Double
    var motion: MotionKind = .kenBurns
    var transition: TransitionKind = .crossDissolve
    var isMuted: Bool = false
    /// gadgetcut_plan shorts_plan reference fields. Optional so Pick JSON projects keep
    /// decoding unchanged; the mapped values live in `role` / `layout`.
    var beat: String?
    var planKind: String?
    var planRole: String?
    var planLayout: String?
    var visual: String?
    var sourceRef: String?
    var durationHint: Double?
    /// Original plan media hint kept so a later Pick JSON link can remap media
    /// without touching scene text.
    var planMediaHint: String?

    var effectiveRole: SceneRole {
        if let role { return role }
        switch kind {
        case .hook: return .hook
        case .feature: return .feature
        case .price: return .price
        case .cta: return .cta
        case .intro: return .intro
        case .outro: return .outro
        }
    }

    var mediaStartValue: Double { max(0, mediaStart ?? 0) }

    /// Caption actually drawn on screen and written to the SRT. Falls back to
    /// the narration for scenes saved before captions were stored separately.
    var captionText: String {
        let caption = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return caption.isEmpty ? text : caption
    }

    var imageScaleValue: Double {
        min(max(imageScale ?? 1.0, 0.60), 1.25)
    }

    var fillsFrameValue: Bool { fillsFrame ?? false }

    /// Last usable start offset. The scene may outlast the source; in that case
    /// the composer holds the final frame, which is still valid for a still-ish
    /// ending. The UI shows the real end time so this is not a surprise.
    func maxMediaStart(for asset: MediaAsset?) -> Double {
        guard let asset, asset.duration.isFinite, asset.duration > 0 else { return 0 }
        return max(0, asset.duration - 0.1)
    }

    func clampedMediaStart(for asset: MediaAsset?) -> Double {
        min(max(mediaStartValue, 0), maxMediaStart(for: asset))
    }

    var estimatedDuration: Double {
        let characters = Double(text.count)
        let base = characters * 0.205
        let padding = 0.65
        return min(max(base + padding, 2.0), 9.0).rounded(toPlaces: 2)
    }
}

extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}

// MARK: - Project

struct VoiceProfile: Identifiable, Codable, Equatable {
    /// Stable ID for the label that was the only voice before the library
    /// existed. Keeping it fixed means a migrated profile keeps pointing at the
    /// same files across launches, even before settings are saved again.
    static let legacyReferenceID = UUID(uuidString: "4F0C2B1A-8E6D-4A63-9A7E-2C5D1B0F3E11")!

    var id = UUID()
    var name: String
    var refAudioPath: String
    var refTextPath: String
    var speed: Double = 1.0
    var isFallback: Bool = false
    /// How the reference was created (`VoiceReferenceSource.rawValue`). Empty
    /// for profiles made before provenance was recorded.
    var source: String = ""
    /// Original file name of an imported sample; empty for recordings.
    var sourceName: String = ""
    /// Unix time the reference was last replaced; 0 when unknown.
    var updatedAt: Double = 0

    var refAudioURL: URL { URL(fileURLWithPath: refAudioPath) }
    var refTextURL: URL { URL(fileURLWithPath: refTextPath) }

    /// The audio file still exists. Transcripts are optional (VoxCPM2 ignores
    /// them, and Qwen can fall back to speaker embedding), so they are checked
    /// separately by `hasTranscript`.
    var referenceExists: Bool {
        FileManager.default.fileExists(atPath: refAudioPath)
    }

    var hasTranscript: Bool {
        guard FileManager.default.fileExists(atPath: refTextPath),
              let text = try? String(contentsOf: refTextURL, encoding: .utf8) else {
            return false
        }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct BGMRef: Codable, Equatable {
    var path: String
    var volumeDB: Double = -22
    var fadeIn: Double = 0.5
    var fadeOut: Double = 0.5
    /// Attribution for a track taken from the free music catalog. Empty for
    /// music files the user brought themselves.
    var title: String?
    var creator: String?
    var license: String?
}

// MARK: - Transition SFX

/// Scene-transition sounds. `.none` is the default so projects made before
/// P1-4 keep exporting exactly the same audio.
enum SFXStyle: String, Codable, CaseIterable, Identifiable {
    case none
    case whoosh
    case pop
    case click

    var id: String { rawValue }
    var localizationKey: String { "sfx.style.\(rawValue)" }
    var detailKey: String { "sfx.style.\(rawValue).detail" }
}

struct TransitionSFXSettings: Codable, Equatable {
    var style: SFXStyle = .none
    /// User-supplied or CC0 file. When present it plays instead of the
    /// runtime-synthesized wave. The app bundles no SFX media at all.
    var customPath: String?
    var volumeDB: Double = -18
    /// 0.1…1.0. Shapes the synthesized envelope; a user file only gets a light
    /// gain trim so deliberate recordings keep their character.
    var intensity: Double = 0.6
    /// Slide scene cuts onto BGM onsets. Ignored when no BGM is selected.
    var beatSnap: Bool = false

    var clampedVolumeDB: Double { min(max(volumeDB, -40), -6) }
    var clampedIntensity: Double { min(max(intensity, 0.1), 1) }
    var isEnabled: Bool { style != .none }
}

// MARK: - Thumbnail studio

/// Normalized canvas coordinate (0…1). The origin is top-left, matching
/// SwiftUI gestures; the CoreGraphics renderer flips it when drawing.
struct ThumbnailPoint: Codable, Equatable {
    var x: Double
    var y: Double

    static let center = ThumbnailPoint(x: 0.5, y: 0.5)

    var clamped: ThumbnailPoint {
        ThumbnailPoint(x: min(max(x, 0.04), 0.96), y: min(max(y, 0.04), 0.96))
    }
}

/// One 1080×1920 thumbnail variant. All text is optional so a design can be a
/// pure price card; the renderer skips empty layers.
struct ThumbnailDesign: Identifiable, Codable, Equatable {
    var id = UUID()
    var headline: String = ""
    var priceText: String = ""
    var labelText: String = ""
    /// User image under the text. `nil` falls back to a dark brand gradient.
    var backgroundPath: String?
    /// Optional transparent PNG frame drawn above everything else.
    var framePath: String?
    var headlinePoint = ThumbnailPoint(x: 0.5, y: 0.20)
    var pricePoint = ThumbnailPoint(x: 0.5, y: 0.66)
    var labelPoint = ThumbnailPoint(x: 0.5, y: 0.75)
    var framePoint = ThumbnailPoint(x: 0.5, y: 0.5)
    /// Frame width relative to the 1080pt canvas (0.5…1.4).
    var frameScale: Double = 1.0

    var clampedFrameScale: Double { min(max(frameScale, 0.5), 1.4) }

    /// Three starting points that look good without any dragging: title-first,
    /// hook-first, and feature-first. The user can move every layer afterward.
    static func defaultSet(
        title: String,
        hook: String?,
        price: String,
        features: [String],
        brand: String,
        backgroundPath: String?,
        newLabel: String,
        dealLabel: String,
        pickLabel: String
    ) -> [ThumbnailDesign] {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = cleanTitle.isEmpty ? "GadgetCut" : cleanTitle
        let firstFeature = features.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let secondFeature = features.count > 1
            ? features[1].trimmingCharacters(in: .whitespacesAndNewlines)
            : firstFeature
        let cleanHook = hook?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var first = ThumbnailDesign()
        first.headline = Self.limit(fallback, 54)
        first.priceText = price
        first.labelText = newLabel
        first.backgroundPath = backgroundPath
        first.headlinePoint = ThumbnailPoint(x: 0.5, y: 0.18)
        first.pricePoint = ThumbnailPoint(x: 0.5, y: 0.67)
        first.labelPoint = ThumbnailPoint(x: 0.5, y: 0.76)

        var second = ThumbnailDesign()
        second.headline = Self.limit(cleanHook.isEmpty ? fallback : cleanHook, 60)
        second.priceText = price
        second.labelText = pickLabel.isEmpty ? brand : pickLabel
        second.backgroundPath = backgroundPath
        second.headlinePoint = ThumbnailPoint(x: 0.5, y: 0.25)
        second.pricePoint = ThumbnailPoint(x: 0.5, y: 0.70)
        second.labelPoint = ThumbnailPoint(x: 0.5, y: 0.79)

        var third = ThumbnailDesign()
        third.headline = Self.limit(firstFeature.isEmpty ? fallback : firstFeature, 52)
        third.priceText = price
        third.labelText = dealLabel
        third.backgroundPath = backgroundPath
        third.headlinePoint = ThumbnailPoint(x: 0.5, y: 0.16)
        third.pricePoint = ThumbnailPoint(x: 0.5, y: 0.63)
        third.labelPoint = ThumbnailPoint(x: 0.5, y: 0.72)
        if !secondFeature.isEmpty {
            third.labelText = dealLabel.isEmpty ? Self.limit(secondFeature, 18) : dealLabel
        }

        return [first, second, third]
    }

    private static func limit(_ text: String, _ count: Int) -> String {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard collapsed.count > count else { return collapsed }
        return String(collapsed.prefix(count)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

/// The editable film content that can differ between 16:9 and 9:16.
///
/// A new project stores nothing here, so both ratios show the same scenes,
/// intro and outro. Once one ratio is edited, AppModel snapshots it under that
/// ratio's key; the other ratio keeps either its own snapshot or the shared
/// live fields. This is copy-on-write, not two empty projects.
struct AspectContent: Codable, Equatable {
    var scenes: [Scene]
    var intro: MediaAsset?
    var outro: MediaAsset?
    var bgm: BGMRef?
}

struct Project: Identifiable, Codable, Equatable {
    var schemaVersion: Int = 1
    var id = UUID()
    var title: String
    var aspect: Aspect = .landscape
    var stylePresetID: String = StylePreset.pricePunch.id
    /// Selected entry from `AppSettings.voiceProfiles`. `nil` means "use the
    /// app-wide active voice", which is also what older projects fall back to.
    var voiceProfileID: UUID?
    var subtitle: SubtitleSettings = SubtitleSettings()
    /// Optional so projects saved before T-059 still decode; `nil` is the
    /// original minimal overlay.
    var overlay: OverlaySettings?
    /// Hook/CTA alternatives. Optional for projects saved before the shopping
    /// template existed.
    var variants: VariantSet?
    /// Set on throwaway copies queued by the variant batch, so filenames carry
    /// `-H1C2` without changing the title shown on intro cards.
    var exportLabel: String?
    var products: [Product]
    var scenes: [Scene]
    /// Thumbnail studio designs. Optional because projects saved before the
    /// studio existed fall back to the hook-still sidecar.
    var thumbnailDesigns: [ThumbnailDesign]?
    var intro: MediaAsset?
    var outro: MediaAsset?
    var bgm: BGMRef?
    /// Per-ratio edits keyed by `Aspect.rawValue`. The live fields above are
    /// used for `aspect`; entries here hold ratios that diverged. Missing key
    /// means "same as the live fields", which is how a fresh project starts.
    var aspectContents: [String: AspectContent]?
    /// Transition sounds and beat snapping. Optional so projects saved before
    /// P1-4 decode with both features off.
    var sfx: TransitionSFXSettings?
    /// Language code the narration was translated into ("en" / "ko").
    /// `nil` means the project speaks its original language.
    var translationTarget: String?
    /// gadgetcut_plan shorts_plan side data kept for reference and manual application.
    /// Optional so existing Pick JSON projects decode unchanged.
    var promise: String?
    var planSchema: String?
    var planHooks: [String]?
    var planCTAs: [String]?
    var thumbnailCopy: [String]?
    var descriptionPoints: [String]?
    /// gadgetcut_plan description points the user chose to include in the export draft.
    var descriptionDraftPoints: [String]?
    var planReviewText: String?
    /// `product.pickRef` and `product.name` from the imported plan, retained so
    /// "Pick JSON 연결" still works after the plan file moves.
    var planPickRef: String?
    var planProductName: String?
    var outputFolder: String = NSString(string: "~/Movies/GadgetCut").expandingTildeInPath
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// Voice language for a dubbed project. Only set while translated scenes
    /// exist, so reverting a translation restores the original voice too.
    var dubbingLanguage: String? {
        guard let translationTarget else { return nil }
        guard scenes.contains(where: { $0.originalText != nil }) else { return nil }
        return translationTarget == "ko" ? "Korean" : "English"
    }

    var totalDuration: Double {
        scenes.reduce(0) { $0 + $1.duration }
    }

    var product: Product? { products.first }

    // MARK: Per-ratio content

    /// Snapshot of the fields a ratio can edit independently.
    var liveContent: AspectContent {
        AspectContent(scenes: scenes, intro: intro, outro: outro, bgm: bgm)
    }

    mutating func apply(_ content: AspectContent) {
        scenes = content.scenes
        intro = content.intro
        outro = content.outro
        bgm = content.bgm
    }

    /// Copies the live film into `ratio`'s own snapshot, replacing whatever
    /// that ratio had edited before. The active ratio is untouched. Subtitle
    /// position/style stay per ratio; they have their own copy action.
    mutating func applyLiveContent(to ratio: Aspect) {
        guard ratio.rawValue != aspect.rawValue else { return }
        var contents = aspectContents ?? [:]
        contents[ratio.rawValue] = liveContent
        aspectContents = contents
    }

    /// The film as it should play for `ratio`: its own snapshot when that
    /// ratio diverged, otherwise the shared live content (auto-filled).
    func resolved(for ratio: Aspect) -> Project {
        var copy = self
        copy.aspect = ratio
        if ratio.rawValue != aspect.rawValue,
           let content = aspectContents?[ratio.rawValue] {
            copy.apply(content)
        }
        return copy
    }

    /// Whether `ratio` already has edits separate from the live film.
    func hasDedicatedContent(for ratio: Aspect) -> Bool {
        aspectContents?[ratio.rawValue] != nil
    }

    /// Keeps the active ratio's snapshot in step with the live fields. The
    /// live fields are authoritative while a ratio is open; a snapshot left
    /// behind by an earlier switch would otherwise restore older edits after
    /// the project is reopened.
    mutating func syncActiveAspectSnapshot() {
        guard var contents = aspectContents else { return }
        contents[aspect.rawValue] = liveContent
        aspectContents = contents
    }

    /// Copies the project and swaps the hook/CTA narration for one combination.
    /// The copy keeps the project id; the export queue separates jobs by their
    /// variant label instead.
    func applyingVariant(hookIndex: Int, ctaIndex: Int) -> Project {
        var copy = self
        guard var set = copy.variants else { return copy }
        let hook = set.hooks.indices.contains(hookIndex)
            ? NarrationText.cap(set.hooks[hookIndex], limit: NarrationText.scriptLimit)
            : nil
        let cta = set.ctas.indices.contains(ctaIndex)
            ? NarrationText.cap(set.ctas[ctaIndex], limit: NarrationText.scriptLimit)
            : nil
        Self.applyVariantText(hook: hook, cta: cta, to: &copy.scenes)
        // A ratio with its own snapshot has its own hook/CTA scenes. The
        // variant batch must swap those too, or 9:16 would export the
        // original wording while 16:9 exports H1C2.
        if var contents = copy.aspectContents {
            for key in Array(contents.keys) {
                guard var content = contents[key] else { continue }
                Self.applyVariantText(hook: hook, cta: cta, to: &content.scenes)
                contents[key] = content
            }
            copy.aspectContents = contents
        }
        set.selectedHook = min(max(hookIndex, 0), max(set.hooks.count - 1, 0))
        set.selectedCTA = min(max(ctaIndex, 0), max(set.ctas.count - 1, 0))
        copy.variants = set
        return copy
    }

    private static func applyVariantText(hook: String?, cta: String?, to scenes: inout [Scene]) {
        if let hook,
           let index = scenes.firstIndex(where: { $0.effectiveRole == .hook }) {
            scenes[index].text = hook
            scenes[index].subtitle = NarrationText.caption(for: hook)
            scenes[index].duration = scenes[index].estimatedDuration
        }
        if let cta,
           let index = scenes.firstIndex(where: { $0.effectiveRole == .cta }) {
            scenes[index].text = cta
            scenes[index].subtitle = NarrationText.caption(for: cta)
            scenes[index].duration = scenes[index].estimatedDuration
        }
    }

    /// Keeps the variant list in sync when the hook or CTA scene is edited by
    /// hand, so re-selecting that variant restores the newer wording.
    mutating func syncVariantText(for sceneID: UUID) {
        guard var set = variants,
              let scene = scenes.first(where: { $0.id == sceneID }) else { return }
        switch scene.effectiveRole {
        case .hook where set.hooks.indices.contains(set.selectedHook):
            set.hooks[set.selectedHook] = scene.text
        case .cta where set.ctas.indices.contains(set.selectedCTA):
            set.ctas[set.selectedCTA] = scene.text
        default:
            return
        }
        variants = set
    }

    mutating func selectVariant(hookIndex: Int? = nil, ctaIndex: Int? = nil) {
        guard var set = variants else { return }
        if let hookIndex, set.hooks.indices.contains(hookIndex) {
            set.selectedHook = hookIndex
            if let sceneIndex = scenes.firstIndex(where: { $0.effectiveRole == .hook }) {
                let text = String(set.hooks[hookIndex].prefix(NarrationText.scriptLimit))
                scenes[sceneIndex].text = text
                scenes[sceneIndex].subtitle = NarrationText.caption(for: text)
                scenes[sceneIndex].duration = scenes[sceneIndex].estimatedDuration
            }
        }
        if let ctaIndex, set.ctas.indices.contains(ctaIndex) {
            set.selectedCTA = ctaIndex
            if let sceneIndex = scenes.firstIndex(where: { $0.effectiveRole == .cta }) {
                let text = String(set.ctas[ctaIndex].prefix(NarrationText.scriptLimit))
                scenes[sceneIndex].text = text
                scenes[sceneIndex].subtitle = NarrationText.caption(for: text)
                scenes[sceneIndex].duration = scenes[sceneIndex].estimatedDuration
            }
        }
        variants = set
    }

    /// Re-derives stored captions with the current caption rules. Projects
    /// saved by an older build kept the narration as the caption, so opening
    /// one looked unchanged even though the caption logic had moved on. This
    /// is a local string operation: no script regeneration, no network. A
    /// caption the user changed by hand (anything other than the narration or
    /// empty) is left alone.
    mutating func refreshDerivedCaptions() {
        func refresh(_ scenes: inout [Scene]) {
            for index in scenes.indices {
                let current = scenes[index].subtitle?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard current.isEmpty || current == scenes[index].text else { continue }
                let derived = NarrationText.caption(for: scenes[index].text)
                if !derived.isEmpty { scenes[index].subtitle = derived }
            }
        }
        refresh(&scenes)
        if var contents = aspectContents {
            for key in Array(contents.keys) {
                guard var content = contents[key] else { continue }
                refresh(&content.scenes)
                contents[key] = content
            }
            aspectContents = contents
        }
    }

    mutating func touch() {
        updatedAt = Date()
    }
}

// MARK: - Script draft

struct ScriptSceneDraft: Codable, Equatable {
    var kind: SceneKind
    var text: String
    /// Derived caption. Not part of the LLM contract; filled locally after
    /// decoding so the spoken text can stay long.
    var subtitle: String? = nil
    var visual: String?
    var keyword: String?
    /// Shopping-template beat; `proof` maps to a feature-kind scene.
    var role: SceneRole?
}

struct ScriptDraft: Codable, Equatable {
    var title: String
    var hook: String?
    var scenes: [ScriptSceneDraft]
    var description: String?
    var titleVariants: [String]?
    /// 3 A/B hooks and 2 CTAs for the shopping template. Optional so replies
    /// from older prompts and old cached drafts still decode.
    var hookVariants: [String]?
    var ctaVariants: [String]?
}

// MARK: - Import report

enum ImportSeverity: String, Codable {
    case ok
    case warning
    case error

    var localizationKey: String { "import.severity.\(rawValue)" }
}

struct ImportCheck: Identifiable, Equatable {
    var id = UUID()
    var severity: ImportSeverity
    var titleKey: String
    var detail: String
    var isDetailLiteral: Bool = true
}

struct ImportReport {
    var checks: [ImportCheck]
    var blockingError: AppError?
    var warnings: [String] {
        checks.filter { $0.severity == .warning }.map(\.detail)
    }

    var blockingCount: Int { checks.filter { $0.severity == .error }.count }
    var warningCount: Int { warnings.count }
    var okCount: Int { checks.filter { $0.severity == .ok }.count }

    var score: Int {
        guard blockingCount == 0 else { return 0 }
        return max(30, 100 - warningCount * 11)
    }
}

// MARK: - Timeline

struct TimedScene: Identifiable, Equatable {
    var scene: Scene
    var start: Double
    var end: Double
    var id: UUID { scene.id }
    var duration: Double { end - start }
}

struct Timeline: Equatable {
    var scenes: [TimedScene]
    var totalDuration: Double
    var fps: Int = 30

    static let empty = Timeline(scenes: [], totalDuration: 0)

    func scene(at time: Double) -> TimedScene? {
        guard !scenes.isEmpty else { return nil }
        let clamped = min(max(time, 0), max(totalDuration - 0.001, 0))
        return scenes.first { clamped >= $0.start && clamped < $0.end } ?? scenes.last
    }
}

// MARK: - Export

struct ExportRequest: Equatable {
    var aspects: Set<Aspect> = [.landscape, .portrait]
    var fps: Int = 30
    var includeBGM: Bool = true
    var includeIntroOutro: Bool = true
}

enum ExportPhase: Equatable {
    case idle
    case preparing
    case rendering(progress: Double, message: String)
    case finished(urls: [URL])
    case failed(AppError)
}
