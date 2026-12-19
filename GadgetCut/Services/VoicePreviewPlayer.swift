import AppKit
import Observation

/// Plays short synthesized samples (voice auditions) and reports when the
/// sound ends so a play/stop button can flip back on its own. One instance
/// owns one `NSSound`, so starting a new sample always stops the previous one.
@MainActor
@Observable
final class VoicePreviewPlayer {
    private(set) var isPlaying = false
    private(set) var playingURL: URL?

    private var sound: NSSound?
    private let delegate = SoundDelegate()

    init() {
        delegate.onFinish = { [weak self] in self?.handleFinished() }
    }

    func play(url: URL) {
        stop()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let sound = NSSound(contentsOf: url, byReference: true) else { return }
        sound.delegate = delegate
        self.sound = sound
        playingURL = url
        isPlaying = true
        sound.play()
    }

    func stop() {
        sound?.stop()
        sound = nil
        isPlaying = false
        playingURL = nil
    }

    private func handleFinished() {
        sound = nil
        isPlaying = false
        playingURL = nil
    }
}

private final class SoundDelegate: NSObject, NSSoundDelegate {
    var onFinish: (@MainActor () -> Void)?

    func sound(_ sound: NSSound, didFinishPlaying flag: Bool) {
        Task { @MainActor in onFinish?() }
    }
}
