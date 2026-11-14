import Foundation

// MARK: - LLMModelCatalog

/// Parses model lists from OpenAI-compatible servers and the common Ollama
/// shape. Zen Free Proxy returns the OpenAI `{ "data": [{ "id": ... }] }`
/// form, but accepting both keeps custom endpoints usable.
enum LLMModelCatalog {
    enum CatalogError: LocalizedError {
        case badBaseURL
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .badBaseURL: return "The base URL is not valid."
            case .invalidResponse: return "The /models response did not contain a model list."
            }
        }
    }

    /// Derives the `/models` URL from the user's chat base URL. A URL that
    /// already ends in `/models` is used as-is; `/chat/completions` is trimmed.
    static func modelsURL(baseURL: String) -> URL? {
        guard var base = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              base.scheme != nil, base.host != nil else { return nil }
        if base.path.count > 1, base.path.hasSuffix("/") {
            base.deleteLastPathComponent()
        }
        if base.path.hasSuffix("/chat/completions") {
            base.deleteLastPathComponent()
            base.deleteLastPathComponent()
        }
        if base.path.hasSuffix("/models") {
            return base
        }
        base.appendPathComponent("models")
        return base
    }

    static func parse(_ data: Data) throws -> [String] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CatalogError.invalidResponse
        }

        var ids: [String] = []
        if let rows = root["data"] as? [[String: Any]] {
            ids = rows.compactMap(modelID)
        } else if let rows = root["models"] as? [[String: Any]] {
            ids = rows.compactMap(modelID)
        }

        var seen = Set<String>()
        let unique = ids
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        guard !unique.isEmpty else { throw CatalogError.invalidResponse }
        return unique
    }

    private static func modelID(_ row: [String: Any]) -> String? {
        row["id"] as? String
            ?? row["name"] as? String
            ?? row["model"] as? String
    }
}
