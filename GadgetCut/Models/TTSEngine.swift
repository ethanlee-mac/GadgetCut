import Foundation

// MARK: - TTSEngine

/// Selectable local neural TTS engine. The macOS `say` voice is not a choice
/// here: it is only the fallback when the sidecar cannot run.
enum TTSEngine: String, Codable, CaseIterable, Identifiable {
    case qwen

    var id: String { rawValue }

    /// Product names are not localized.
    var displayName: String {
        switch self {
        case .qwen: return "Qwen3-TTS 1.7B"
        }
    }

    /// Qwen3-TTS conditions on the reference transcript, so a missing
    /// ref.txt blocks synthesis.
    var requiresReferenceTranscript: Bool {
        self == .qwen
    }

    /// Used in logs and status text.
    var logName: String {
        switch self {
        case .qwen: return "qwen"
        }
    }
}
