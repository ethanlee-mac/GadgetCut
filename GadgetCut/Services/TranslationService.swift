import Foundation

// MARK: - TranslationService

/// Translates scene narration with the configured OpenAI-compatible provider.
///
/// The result is applied to `Scene.text` (so the same sentence is spoken and
/// captioned) while the previous wording stays in `Scene.originalText`.
struct TranslationService {
    enum Target: String, CaseIterable, Identifiable {
        case english = "en"
        case korean = "ko"

        var id: String { rawValue }

        /// Language name the TTS engines understand.
        var ttsLanguage: String {
            self == .korean ? "Korean" : "English"
        }

        var localizationKey: String {
            switch self {
            case .english: return "translate.target.english"
            case .korean: return "translate.target.korean"
            }
        }

        var displayName: String {
            L10n.string(localizationKey, language: .system)
        }
    }

    enum Phase: Equatable {
        case idle
        case translating
        case failed(String)
    }

    struct Payload: Decodable {
        let translations: [String]
    }

    /// Translates the given scenes and returns the new text per scene id.
    /// Empty scenes are skipped and keep their original wording.
    func translate(
        scenes: [Scene],
        target: Target,
        settings: AppSettings,
        apiKey: String
    ) async throws -> [UUID: String] {
        let speakable = scenes.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !speakable.isEmpty else { return [:] }

        let prompt = """
        You translate short product-video narration.
        Translate every input line into \(target == .korean ? "Korean" : "English").
        Rules: keep product names, model numbers, prices and units as they are;
        keep one line per input line and the same order; do not add commentary;
        write dimensions as spoken words (가로 11센티미터, 세로 11센티미터, 높이 5센티미터)
        instead of the × symbol; do not number the lines; return only a JSON object.
        """
        let user = """
        Translate these \(speakable.count) lines into \(target == .korean ? "Korean" : "English").

        \(speakable.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n"))

        Answer with {"translations": ["..."]} and exactly \(speakable.count) entries.
        """

        let response = try await ScriptService().request(prompt: prompt, user: user, settings: settings, apiKey: apiKey)
        let payload = try Self.decode(response.content)
        guard payload.translations.count == speakable.count else {
            throw AppError(
                .net,
                5,
                messageKey: "error.net.translate",
                detail: "expected \(speakable.count) translations, got \(payload.translations.count)"
            )
        }
        var result: [UUID: String] = [:]
        for (index, scene) in speakable.enumerated() {
            let translated = payload.translations[index].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !translated.isEmpty else { continue }
            result[scene.id] = translated
        }
        return result
    }

    static func decode(_ raw: String) throws -> Payload {
        let cleaned = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = cleaned.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw AppError(.net, 5, messageKey: "error.net.translate", detail: String(cleaned.prefix(200)))
        }
        return payload
    }
}
