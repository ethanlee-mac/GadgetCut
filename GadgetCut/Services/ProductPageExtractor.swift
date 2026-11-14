import Foundation

// MARK: - ProductPageExtractor

/// Turns a product page into Pick JSON v2.
///
/// The parsing half is pure so it can be tested without a browser: given the
/// page HTML and the image sizes the page reported, it produces the same
/// fields the existing import pipeline expects.
enum ProductPageExtractor {
    /// One image the page offered, with the size it was rendered at.
    struct CandidateImage: Equatable {
        let url: String
        let width: Int
    }

    struct Extracted: Equatable {
        var title: String = ""
        var priceText: String = ""
        var brand: String = ""
        var description: String = ""
        var images: [String] = []
        var videos: [String] = []
        var marketplace: String = ""
        var sourceURL: String = ""

        var isUsable: Bool {
            !title.isEmpty && (!images.isEmpty || !videos.isEmpty)
        }
    }

    /// Images below this width are thumbnails, not product shots.
    static let minimumImageWidth = 400

    // MARK: Parsing

    static func parse(
        html: String,
        pageURL: String,
        images: [CandidateImage] = [],
        videos: [String] = []
    ) -> Extracted {
        var result = Extracted()
        result.sourceURL = pageURL
        result.marketplace = marketplaceLabel(for: pageURL)

        let product = productObject(in: html)
        let jsonLDImages = product.flatMap { stringArray($0["image"]) } ?? []
        let jsonLDVideos = product.flatMap { stringArray($0["contentUrl"]) } ?? []

        // 1. Title
        let jsonLDTitle = product.flatMap { $0["name"] as? String }
        let ogTitle = metaContent(in: html, property: "og:title")
        result.title = firstNonEmpty(jsonLDTitle, ogTitle, htmlTitle(in: html))

        // 2. Brand
        var brand = ""
        if let raw = product?["brand"] {
            if let name = raw as? String {
                brand = name
            } else if let dict = raw as? [String: Any] {
                brand = (dict["name"] as? String) ?? ""
            }
        }
        result.brand = firstNonEmpty(brand, metaContent(in: html, property: "og:site_name"))

        // 3. Price
        var price = ""
        if let offers = product?["offers"] {
            price = priceText(from: offers)
        }
        if price.isEmpty {
            price = firstNonEmpty(
                metaContent(in: html, property: "product:price:amount"),
                metaContent(in: html, property: "og:price:amount"),
                priceFromItemProp(in: html)
            )
        }
        if price.isEmpty {
            price = priceFromText(in: html)
        }
        result.priceText = price

        // 4. Description
        let description = product.flatMap { $0["description"] as? String }
        result.description = firstNonEmpty(description, metaContent(in: html, property: "og:description"))

        // 5. Media
        var collected: [String] = []
        collected += jsonLDImages
        collected += images.map(\.url)
        if let ogImage = metaContent(in: html, property: "og:image") {
            collected.append(ogImage)
        }
        if let twitterImage = metaContent(in: html, property: "twitter:image") {
            collected.append(twitterImage)
        }
        let knownWidths = Dictionary(images.map { (normalizeURL($0.url), $0.width) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var picked: [String] = []
        for raw in collected {
            let url = absoluteURL(raw, relativeTo: pageURL)
            guard !url.isEmpty, url.hasPrefix("http") else { continue }
            let key = normalizeURL(url)
            guard !seen.contains(key) else { continue }
            if let width = knownWidths[key], width > 0, width < minimumImageWidth { continue }
            seen.insert(key)
            picked.append(url)
            if picked.count >= 24 { break }
        }
        result.images = picked

        var videoSeen = Set<String>()
        var pickedVideos: [String] = []
        for raw in jsonLDVideos + videos + [metaContent(in: html, property: "og:video") ?? ""] {
            let url = absoluteURL(raw, relativeTo: pageURL)
            guard !url.isEmpty, url.hasPrefix("http") else { continue }
            let lower = url.lowercased()
            guard lower.hasSuffix(".mp4") || lower.contains(".mp4?") || lower.contains("/video/") else { continue }
            let key = normalizeURL(url)
            guard !videoSeen.contains(key) else { continue }
            videoSeen.insert(key)
            pickedVideos.append(url)
            if pickedVideos.count >= 6 { break }
        }
        result.videos = pickedVideos

        return result
    }

    /// Builds the Pick payload the rest of the app already understands.
    static func payload(from extracted: Extracted) -> PickPayload {
        PickPayload(
            v: 2,
            url: extracted.sourceURL,
            marketplace: extracted.marketplace.isEmpty ? nil : extracted.marketplace,
            title: extracted.title,
            brand: extracted.brand.isEmpty ? nil : extracted.brand,
            priceText: extracted.priceText.isEmpty ? nil : extracted.priceText,
            images: extracted.images,
            features: [],
            videos: extracted.videos,
            description: extracted.description.isEmpty ? nil : extracted.description
        )
    }

    // MARK: JSON-LD

    private static func productObject(in html: String) -> [String: Any]? {
        for block in jsonLDBlocks(in: html) {
            if let object = productObject(in: block) { return object }
        }
        return nil
    }

    private static func productObject(in value: Any) -> [String: Any]? {
        if let array = value as? [Any] {
            for element in array {
                if let found = productObject(in: element) { return found }
            }
            return nil
        }
        guard let dictionary = value as? [String: Any] else { return nil }
        if let type = dictionary["@type"] {
            let names: [String]
            if let single = type as? String {
                names = [single]
            } else if let many = type as? [String] {
                names = many
            } else {
                names = []
            }
            if names.contains(where: { $0.lowercased() == "product" }) {
                return dictionary
            }
        }
        if let graph = dictionary["@graph"] {
            if let found = productObject(in: graph) { return found }
        }
        if let mainEntity = dictionary["mainEntity"] {
            if let found = productObject(in: mainEntity) { return found }
        }
        return nil
    }

    private static func jsonLDBlocks(in html: String) -> [Any] {
        let pattern = "<script[^>]*type\\s*=\\s*[\"']application/ld\\+json[\"'][^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return regex.matches(in: html, options: [], range: range).compactMap { match in
            guard let bodyRange = Range(match.range(at: 1), in: html) else { return nil }
            let body = String(html[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = body.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        }
    }

    private static func priceText(from offers: Any) -> String {
        if let array = offers as? [Any] {
            for element in array {
                let text = priceText(from: element)
                if !text.isEmpty { return text }
            }
            return ""
        }
        guard let dictionary = offers as? [String: Any] else {
            return (offers as? String) ?? ""
        }
        let price = dictionary["price"] ?? dictionary["lowPrice"]
        let currency = dictionary["priceCurrency"] as? String
        guard let price else { return "" }
        if let number = price as? Double {
            let formatted = String(format: number == number.rounded() ? "%.0f" : "%.2f", number)
            return currency.map { "\(formatted) \($0)" } ?? formatted
        }
        if let text = price as? String {
            return currency.map { "\(text) \($0)" } ?? text
        }
        return ""
    }

    // MARK: HTML helpers

    private static func metaContent(in html: String, property: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            "<meta[^>]+(?:property|name)\\s*=\\s*[\"']\(escaped)[\"'][^>]*content\\s*=\\s*[\"']([^\"']*)[\"']",
            "<meta[^>]+content\\s*=\\s*[\"']([^\"']*)[\"'][^>]*(?:property|name)\\s*=\\s*[\"']\(escaped)[\"']"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            guard let match = regex.firstMatch(in: html, options: [], range: range),
                  let valueRange = Range(match.range(at: 1), in: html) else { continue }
            let value = String(html[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }

    private static func htmlTitle(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<title[^>]*>(.*?)</title>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              let valueRange = Range(match.range(at: 1), in: html) else { return nil }
        let value = String(html[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func priceFromItemProp(in html: String) -> String? {
        let pattern = "<[^>]*itemprop\\s*=\\s*[\"']price[\"'][^>]*content\\s*=\\s*[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              let valueRange = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Last resort: look for a currency-marked number in the visible text.
    private static func priceFromText(in html: String) -> String {
        let text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // "46.10 USD" / "1,234.50 EUR"
        let codeFirst = "([0-9][0-9., ]*)\\s*(USD|EUR|KRW|JPY|CNY|RMB|₩|\\$|€|¥)"
        // "$46.10" / "€ 19,99"
        let symbolFirst = "([$€¥₩])\\s*([0-9][0-9., ]*)"
        if let regex = try? NSRegularExpression(pattern: codeFirst, options: [.caseInsensitive]) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: range),
               let numberRange = Range(match.range(at: 1), in: text),
               let codeRange = Range(match.range(at: 2), in: text) {
                let number = cleanNumber(String(text[numberRange]))
                let code = String(text[codeRange]).uppercased()
                return "\(number) \(currencyCode(code))"
            }
        }
        if let regex = try? NSRegularExpression(pattern: symbolFirst, options: []) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: range),
               let symbolRange = Range(match.range(at: 1), in: text),
               let numberRange = Range(match.range(at: 2), in: text) {
                let number = cleanNumber(String(text[numberRange]))
                let code = String(text[symbolRange]).uppercased()
                return "\(number) \(currencyCode(code))"
            }
        }
        return ""
    }

    private static func cleanNumber(_ raw: String) -> String {
        raw.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: "")
    }

    private static func currencyCode(_ symbol: String) -> String {
        switch symbol {
        case "₩": return "KRW"
        case "$": return "USD"
        case "€": return "EUR"
        case "¥": return "JPY"
        default: return symbol
        }
    }

    // MARK: URL helpers

    static func marketplaceLabel(for pageURL: String) -> String {
        guard let host = URL(string: pageURL)?.host?.lowercased(), !host.isEmpty else { return "" }
        let known: [String: String] = [
            "aliexpress.com": "ALIEXPRESS",
            "amazon.com": "AMAZON",
            "amazon.co.jp": "AMAZON",
            "amazon.co.kr": "AMAZON",
            "coupang.com": "COUPANG",
            "ebay.com": "EBAY",
            "temu.com": "TEMU",
            "shopee.com": "SHOPEE",
            "tiktok.com": "TIKTOK SHOP"
        ]
        if let label = known[host] { return label }
        if host.hasSuffix(".aliexpress.com") { return "ALIEXPRESS" }
        if host.hasSuffix(".amazon.com") || host.hasSuffix(".amazon.co.jp") || host.hasSuffix(".amazon.co.kr") {
            return "AMAZON"
        }
        // Drop the "www" / "m" prefix and the public suffix, then use what is left.
        var parts = host.split(separator: ".").map(String.init)
        if let first = parts.first, first == "www" || first == "m" {
            parts.removeFirst()
        }
        let twoPartSuffixes = ["co.jp", "co.kr", "co.uk", "com.au", "com.br", "com.mx", "co.in"]
        if parts.count >= 3 {
            let suffix = "\(parts[parts.count - 2]).\(parts[parts.count - 1])"
            parts.removeLast(twoPartSuffixes.contains(suffix) ? 2 : 1)
        } else if parts.count == 2 {
            parts.removeLast()
        }
        let label = parts.last ?? host
        return label.uppercased()
    }

    static func absoluteURL(_ raw: String, relativeTo base: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("data:") else { return "" }
        if trimmed.hasPrefix("//") {
            let scheme = URL(string: base)?.scheme ?? "https"
            return "\(scheme):\(trimmed)"
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return trimmed }
        guard let baseURL = URL(string: base), let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL else {
            return trimmed
        }
        return resolved.absoluteString
    }

    /// Query strings make the same image look different on every page load.
    private static func normalizeURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw) else { return raw }
        components.query = nil
        components.fragment = nil
        return components.url?.absoluteString ?? raw
    }

    private static func firstNonEmpty(_ values: String?...) -> String {
        for value in values {
            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private static func stringArray(_ value: Any?) -> [String] {
        guard let value else { return [] }
        if let single = value as? String { return single.isEmpty ? [] : [single] }
        if let array = value as? [Any] {
            return array.compactMap { $0 as? String }.filter { !$0.isEmpty }
        }
        if let dict = value as? [String: Any], let url = dict["url"] as? String {
            return url.isEmpty ? [] : [url]
        }
        return []
    }
}
