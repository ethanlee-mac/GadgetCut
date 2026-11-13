import Foundation

// MARK: - CaptionChunker

/// Splits a scene sentence into short word chunks and shows the one matching
/// the current playback position. TTS returns one audio file per scene, so the
/// chunk timing is proportional to visible character count: a long word stays
/// on screen slightly longer, and the chunks always cover the whole scene.
enum CaptionChunker {
    static func chunks(text: String, wordsPerChunk: Int) -> [String] {
        let tokens = text
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }
        let size = min(max(wordsPerChunk, 1), 3)
        var result: [String] = []
        var index = 0
        while index < tokens.count {
            let end = min(index + size, tokens.count)
            result.append(tokens[index..<end].joined(separator: " "))
            index = end
        }
        return result
    }

    /// `progress` is 0...1 inside the scene. The last chunk stays visible for
    /// the remainder of the scene instead of flickering back to the first one.
    static func caption(text: String, progress: Double, wordsPerChunk: Int) -> String {
        let parts = chunks(text: text, wordsPerChunk: wordsPerChunk)
        guard parts.count > 1 else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let clamped = min(max(progress, 0), 0.999_999)
        let weights = parts.map { max(1, $0.count) }
        let total = weights.reduce(0, +)
        var accumulated = 0
        for (index, weight) in weights.enumerated() {
            accumulated += weight
            if clamped < Double(accumulated) / Double(total) {
                return parts[index]
            }
        }
        return parts[parts.count - 1]
    }
}