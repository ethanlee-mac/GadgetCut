import Foundation

/// Serializes AppKit/CoreText drawing across preview and export.
///
/// macOS 26 CoreText is not safe when `NSString`/`CTLine` drawing runs from two
/// threads at once: a preview render on the main thread while an export frame
/// renders on a cooperative thread aborts inside
/// `TAttributes::ApplyFont` with "attempt to insert nil object".
///
/// Reproduced outside the app with two concurrent 1080p draw loops (~1s to
/// crash); the same loop is stable single-threaded. Every path that draws text
/// or composes a frame takes this recursive lock, so preview waits for the
/// in-flight export frame instead of racing it. `NSRecursiveLock` keeps
/// `FrameComposer.render` → `SubtitleRenderer.render` reentrant.
enum RenderGate {
    private static let lock = NSRecursiveLock()

    static func synchronized<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}
