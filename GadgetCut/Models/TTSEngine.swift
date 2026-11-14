import Foundation

// MARK: - TTSEngine

/// Selectable local neural TTS engines. The macOS `say` voice is not a choice
/// here: it is only the fallback when the sidecar cannot run.
enum TTSEngine: String, Codable, CaseIterable, Identifiable {
    case qwen
    case voxcpm2

    var id: String { rawValue }

    /// Product names are not localized.
    var displayName: String {
        switch self {
        case .qwen: return "Qwen3-TTS 1.7B"
        case .voxcpm2: return "VoxCPM2-8bit"
        }
    }

    /// `architecture` (or legacy `model_type`) values in the model's config.json.
    var architectures: Set<String> {
        switch self {
        case .qwen: return ["qwen3_tts"]
        case .voxcpm2: return ["voxcpm2"]
        }
    }

    /// VoxCPM2 clones from audio alone; Qwen3-TTS also conditions on the
    /// transcript, so a missing ref.txt only blocks Qwen.
    var requiresReferenceTranscript: Bool {
        self == .qwen
    }

    /// Used in logs and status text.
    var logName: String {
        switch self {
        case .qwen: return "qwen"
        case .voxcpm2: return "voxcpm2"
        }
    }
}
