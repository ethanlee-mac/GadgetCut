import Foundation

// MARK: - ScriptService

@MainActor
final class ScriptService {
    enum Source: String {
        case llm
        case local
    }

    struct Result {
        var draft: ScriptDraft
        var source: Source
        var usage: TokenUsage?
    }

    struct TokenUsage: Equatable {
        var prompt: Int
        var completion: Int
        var total: Int
    }

    struct SceneRewrite: Equatable {
        var text: String
        var keyword: String?
    }

    struct SceneRewriteResult {
        var rewrite: SceneRewrite
        var source: Source
        var usage: TokenUsage?
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        session = URLSession(configuration: configuration)
    }

    // MARK: Generate

    func generate(product: Product, settings: AppSettings, apiKey: String, language: AppLanguage) async throws -> Result {
        DebugLogger.shared.info("Script", "generate start · preset=\(settings.stylePresetID) · model=\(settings.llmModel)")
        guard !apiKey.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError(.net, 3, messageKey: "error.net.noKey", detail: "No API key configured")
        }
        let prompt = try PromptLibrary.prompt(presetID: settings.stylePresetID, language: language)
        let userPayload = try PromptLibrary.userMessage(product: product, language: language)

        var lastError: Error = AppError.llmFailed
        for attempt in 1...2 {
            do {
                let response = try await request(
                    prompt: prompt,
                    user: userPayload,
                    settings: settings,
                    apiKey: apiKey
                )
                let draft = try PromptLibrary.decodeDraft(response.content)
                DebugLogger.shared.info("Script", "attempt \(attempt) ok · \(draft.scenes.count) scenes · tokens \(response.usage?.total ?? 0)")
                return Result(draft: draft, source: .llm, usage: response.usage)
            } catch {
                lastError = error
                DebugLogger.shared.warn("Script", "attempt \(attempt) failed: \(error.localizedDescription)")
                if attempt == 1 {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                }
            }
        }
        throw AppError(.net, 2, messageKey: "error.net.script", detail: lastError.localizedDescription)
    }

    // MARK: Scene rewrite

    /// Rewrites exactly one scene and keeps the rest of the script untouched.
    /// Without an API key (or after two failed attempts) the deterministic local
    /// alternative is returned instead, so the button always does something.
    func rewriteScene(
        product: Product,
        scene: Scene,
        allScenes: [Scene],
        settings: AppSettings,
        apiKey: String,
        language: AppLanguage
    ) async -> SceneRewriteResult {
        let fallback = localRewrite(product: product, scene: scene, allScenes: allScenes, language: language)
        guard !apiKey.trimmingCharacters(in: .whitespaces).isEmpty else {
            DebugLogger.shared.info("Script", "scene rewrite · local draft (no API key)")
            return SceneRewriteResult(rewrite: fallback, source: .local, usage: nil)
        }

        let prompt = PromptLibrary.rewritePrompt(language: language)
        let user = PromptLibrary.rewriteMessage(
            product: product,
            scene: scene,
            allScenes: allScenes,
            language: language
        )
        var lastError: Error = AppError.llmFailed
        for attempt in 1...2 {
            do {
                let response = try await request(prompt: prompt, user: user, settings: settings, apiKey: apiKey)
                let rewrite = try PromptLibrary.decodeRewrite(response.content)
                DebugLogger.shared.info("Script", "scene rewrite ok · attempt \(attempt) · tokens \(response.usage?.total ?? 0)")
                return SceneRewriteResult(rewrite: rewrite, source: .llm, usage: response.usage)
            } catch {
                lastError = error
                DebugLogger.shared.warn("Script", "scene rewrite attempt \(attempt) failed: \(error.localizedDescription)")
                if attempt == 1 {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                }
            }
        }
        DebugLogger.shared.warn("Script", "scene rewrite falling back to local alternative: \(lastError.localizedDescription)")
        return SceneRewriteResult(rewrite: fallback, source: .local, usage: nil)
    }

    /// Deterministic alternate phrasing used when the LLM is unavailable.
    func localRewrite(product: Product, scene: Scene, allScenes: [Scene], language: AppLanguage) -> SceneRewrite {
        let source = product.source
        let ko = language.resolvedCode == "ko"
        let price = source.resolvedPrice
        let keywordPrice = price.replacingOccurrences(of: "USD ", with: "$")
        let shortTitle = NarrationText.shortTitle(source.resolvedTitle)
        let used = Set(allScenes.filter { $0.id != scene.id }.map { $0.text })
        let featureCandidates = NarrationText.lines(features: source.features, description: source.description, limit: 4)
            .filter { !used.contains($0) }
        let nextFeature = featureCandidates.first ?? NarrationText.lines(
            features: source.features,
            description: source.description,
            limit: 4
        ).first

        let text: String
        let keyword: String?
        switch scene.kind {
        case .hook:
            if ko {
                let options = [
                    "\(shortTitle), \(keywordPrice)면 살 만한가?",
                    "이 가격에 이 구성이라고? \(shortTitle)",
                    "\(keywordPrice)짜리 \(shortTitle), 진짜 쓸 만할까?"
                ]
                let pick = options.first { $0 != scene.text } ?? options[0]
                text = pick
                keyword = keywordPrice
            } else {
                let options = [
                    "\(shortTitle) for \(keywordPrice)? Is it worth it?",
                    "This \(shortTitle) costs only \(keywordPrice)?",
                    "\(keywordPrice) for this \(shortTitle)? Let's check."
                ]
                let pick = options.first { $0 != scene.text } ?? options[0]
                text = pick
                keyword = keywordPrice
            }
        case .feature:
            if let line = nextFeature, line != scene.text {
                text = line
                keyword = NarrationText.firstKeyword(line)
            } else if ko {
                text = "쓸수록 편한 디테일까지 잘 챙긴 \(shortTitle)입니다"
                keyword = "디테일"
            } else {
                text = "The details make this \(shortTitle) feel more polished"
                keyword = "details"
            }
        case .price:
            if ko {
                text = "\(shortTitle), 지금 \(keywordPrice)에 만나볼 수 있어요"
                keyword = keywordPrice
            } else {
                text = "\(shortTitle) is available now for \(keywordPrice)"
                keyword = keywordPrice
            }
        case .cta:
            if ko {
                text = "자세한 정보와 구매 링크는 설명란에서 확인하세요"
                keyword = "설명란"
            } else {
                text = "Check the description for details and the purchase link"
                keyword = "description"
            }
        case .intro, .outro:
            text = scene.text
            keyword = scene.keyword
        }
        let capped = NarrationText.cap(text, limit: 80)
        return SceneRewrite(text: capped, keyword: keyword)
    }

    // MARK: HTTP

    private struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    private struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let temperature: Double
        let responseFormat: ResponseFormat?

        enum CodingKeys: String, CodingKey {
            case model, messages, temperature
            case responseFormat = "response_format"
        }

        struct ResponseFormat: Codable {
            let type: String
        }
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        struct Usage: Decodable {
            let promptTokens: Int?
            let completionTokens: Int?
            let totalTokens: Int?
            enum CodingKeys: String, CodingKey {
                case promptTokens = "prompt_tokens"
                case completionTokens = "completion_tokens"
                case totalTokens = "total_tokens"
            }
        }
        let choices: [Choice]
        let usage: Usage?
    }

    struct Response {
        var content: String
        var usage: TokenUsage?
    }

    /// Shared chat completion call. The translation service reuses it so both
    /// features talk to the provider in exactly the same way.
    func request(prompt: String, user: String, settings: AppSettings, apiKey: String) async throws -> Response {
        guard var base = URL(string: settings.llmBaseURL) else {
            throw AppError(.net, 1, messageKey: "error.net.badURL", detail: settings.llmBaseURL)
        }
        if !base.path.hasSuffix("/chat/completions") {
            base.appendPathComponent("chat/completions")
        }
        var request = URLRequest(url: base)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let body = ChatRequest(
            model: settings.llmModel,
            messages: [
                ChatMessage(role: "system", content: prompt),
                ChatMessage(role: "user", content: user)
            ],
            temperature: settings.llmTemperature,
            responseFormat: ChatRequest.ResponseFormat(type: "json_object")
        )
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppError(.net, 1, messageKey: "error.net.llm", detail: "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8)?.prefix(400) ?? ""
            throw AppError(.net, 1, messageKey: "error.net.llm", detail: "HTTP \(http.statusCode): \(bodyText)")
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content else {
            throw AppError(.net, 1, messageKey: "error.net.llm", detail: "Empty completion")
        }
        let usage = decoded.usage.map {
            TokenUsage(prompt: $0.promptTokens ?? 0, completion: $0.completionTokens ?? 0, total: $0.totalTokens ?? 0)
        }
        return Response(content: content, usage: usage)
    }

    // MARK: Local deterministic fallback

    /// Offline script builder. This is not presented as AI output: the UI labels it
    /// "local draft" and the user can edit every sentence.
    func localDraft(product: Product, language: AppLanguage) -> ScriptDraft {
        let source = product.source
        let featureLines = NarrationText.lines(
            features: source.features,
            description: source.description,
            limit: 3
        )
        let price = source.resolvedPrice
        let title = source.resolvedTitle
        let shortTitle = NarrationText.shortTitle(title)
        let keywordPrice = price.replacingOccurrences(of: "USD ", with: "$")

        let ko = language.resolvedCode == "ko"
        func scene(_ kind: SceneKind, _ text: String, _ keyword: String?, _ visual: String) -> ScriptSceneDraft {
            ScriptSceneDraft(kind: kind, text: text, visual: visual, keyword: keyword)
        }

        var scenes: [ScriptSceneDraft] = []
        let visuals = ["closeup", "detail", "detail"]
        if ko {
            scenes.append(scene(.hook, "이게 \(keywordPrice)라고?", keywordPrice, "hero"))
            for (index, line) in featureLines.enumerated() {
                scenes.append(scene(.feature, line, firstKeyword(line), visuals[index % visuals.count]))
            }
            scenes.append(scene(.price, "\(shortTitle), 지금 \(price)예요", keywordPrice, "price"))
            scenes.append(scene(.cta, "링크는 설명란에 있어요. 구경해 보세요", "설명란", "cta"))
        } else {
            scenes.append(scene(.hook, "This is only \(keywordPrice)?", keywordPrice, "hero"))
            for (index, line) in featureLines.enumerated() {
                scenes.append(scene(.feature, line, firstKeyword(line), visuals[index % visuals.count]))
            }
            scenes.append(scene(.price, "\(shortTitle) for \(price)", keywordPrice, "price"))
            scenes.append(scene(.cta, "Link in the description. Go take a look", "description", "cta"))
        }

        return ScriptDraft(
            title: title,
            hook: scenes.first?.text,
            scenes: scenes,
            description: source.description,
            titleVariants: [title]
        )
    }

    private func firstKeyword(_ text: String) -> String? {
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "." })
        guard let token = tokens.first(where: { $0.count >= 2 && $0.count <= 14 }) else { return nil }
        return String(token)
    }
}

// MARK: - PromptLibrary

enum PromptLibrary {
    static func prompt(presetID: String, language: AppLanguage) throws -> String {
        let name: String
        switch presetID {
        case StylePreset.informative.id: name = "informative"
        case StylePreset.shortPunch.id: name = "short-punch"
        default: name = "price-punch"
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "prompts"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw AppError(.net, 2, messageKey: "error.net.prompt", detail: "Missing prompt resource: \(name).md")
        }
        let languageLine = language.resolvedCode == "ko"
            ? "All narration must be natural Korean. Keep product and unit names in their original form."
            : "All narration must be natural English."
        return text + "\n\n" + languageLine
    }

    static func userMessage(product: Product, language: AppLanguage) throws -> String {
        let source = product.source
        var payload: [String: Any] = [
            "title": source.resolvedTitle,
            "price": source.resolvedPrice,
            "marketplace": source.resolvedMarketplace,
            "features": source.features,
            "description": source.description ?? ""
        ]
        if let rating = source.rating { payload["rating"] = rating }
        payload["media"] = [
            "images": product.media.filter { $0.kind == .image }.count,
            "videos": product.media.filter { $0.kind == .video }.count
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: Scene rewrite prompt

    static func rewritePrompt(language: AppLanguage) -> String {
        let languageLine = language.resolvedCode == "ko"
            ? "Write the new narration in natural Korean. Keep product and unit names in their original form."
            : "Write the new narration in natural English."
        return """
        You rewrite exactly one scene of a short product video script.
        Rules:
        - Keep the same scene intent (hook, feature, price or call to action).
        - 8 to 24 words; it is spoken in one breath and also shown as one subtitle.
        - Never exceed 80 characters.
        - Do not repeat any of the sibling scenes verbatim.
        - Do not invent specs, prices, discounts or claims that are not in the product data.
        - Return JSON only: {"text": "...", "keyword": "..."}.
        - "keyword" is one short token that already appears in "text"; use "" if none fits.
        """ + "\n" + languageLine
    }

    static func rewriteMessage(
        product: Product,
        scene: Scene,
        allScenes: [Scene],
        language: AppLanguage
    ) -> String {
        let source = product.source
        let siblings: [[String: Any]] = allScenes
            .filter { $0.id != scene.id }
            .map { ["kind": $0.kind.rawValue, "text": $0.text] }
        let payload: [String: Any] = [
            "title": source.resolvedTitle,
            "price": source.resolvedPrice,
            "marketplace": source.resolvedMarketplace,
            "features": source.features,
            "description": source.description ?? "",
            "language": language.resolvedCode,
            "scene": [
                "kind": scene.kind.rawValue,
                "text": scene.text,
                "keyword": scene.keyword ?? ""
            ],
            "siblingScenes": siblings
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func decodeRewrite(_ raw: String) throws -> ScriptService.SceneRewrite {
        let cleaned = stripFences(raw)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "No JSON object in rewrite completion")
        }
        let json = String(cleaned[start...end])
        struct Payload: Decodable {
            let text: String
            let keyword: String?
        }
        guard let data = json.data(using: .utf8) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Not UTF-8")
        }
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Rewrite decode failed: \(error)")
        }
        let text = NarrationText.cap(payload.text, limit: 80)
        guard (8...80).contains(text.count) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Rewrite length \(text.count) outside 8...80")
        }
        var keyword = payload.keyword?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = keyword, !value.isEmpty, !text.localizedCaseInsensitiveContains(value) {
            keyword = NarrationText.firstKeyword(text)
        }
        if keyword?.isEmpty == true { keyword = nil }
        return ScriptService.SceneRewrite(text: text, keyword: keyword)
    }

    static func decodeDraft(_ raw: String) throws -> ScriptDraft {
        let cleaned = stripFences(raw)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "No JSON object in completion")
        }
        let json = String(cleaned[start...end])
        guard let data = json.data(using: .utf8) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Not UTF-8")
        }
        let draft: ScriptDraft
        do {
            draft = try JSONDecoder().decode(ScriptDraft.self, from: data)
        } catch {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Decode failed: \(error)")
        }
        guard (3...12).contains(draft.scenes.count) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Scene count \(draft.scenes.count) outside 3...12")
        }
        guard draft.scenes.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Empty scene text")
        }
        guard draft.scenes.contains(where: { $0.kind == .hook }) else {
            throw AppError(.net, 2, messageKey: "error.net.script", detail: "Missing hook scene")
        }
        return draft
    }

    private static func stripFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let fence = text.range(of: "```", options: .backwards) {
                text = String(text[..<fence.lowerBound])
            }
        }
        return text
    }
}
