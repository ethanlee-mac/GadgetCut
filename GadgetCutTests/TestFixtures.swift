import Foundation
import XCTest
@testable import GadgetCut

// MARK: - TestFixtures

/// Payload and media used by the render/export tests.
///
/// The app itself has no sample document; keeping these in the test bundle
/// means the shipping app carries no demo media.
enum TestFixtures {
    /// Bundle that holds `Fixtures/SampleMedia`.
    static let bundle = Bundle(for: TestFixtureAnchor.self)

    static func mediaURL(_ name: String, extension ext: String) -> URL? {
        bundle.url(forResource: name, withExtension: ext, subdirectory: "SampleMedia")
            ?? bundle.url(forResource: name, withExtension: ext)
    }

    static let payload = PickPayload(
        v: 2,
        url: "https://www.aliexpress.com/item/1005006842.html",
        marketplace: "aliexpress",
        title: "Test GaN Charger",
        brand: "TestBrand",
        priceText: "USD 46.10",
        currency: "USD",
        images: [],
        features: [
            "140W total output with PD 3.1",
            "7 USB-C + 1 USB-A, 8-in-1"
        ],
        videos: [],
        description: "A desktop charging station used by the render tests.",
        hasVideoTag: false,
        rating: "4.9"
    )
}

/// Anchor so `Bundle(for:)` resolves the test bundle.
final class TestFixtureAnchor {}

/// One-shot async gate for race tests: the code under test signals `markStarted()`
/// and suspends in `waitForRelease()` until the test calls `open()`.
final class AsyncGate: @unchecked Sendable {
    private let lock = NSLock()
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var started = false
    private var released = false

    func markStarted() {
        lock.lock()
        started = true
        let continuation = startedContinuation
        startedContinuation = nil
        lock.unlock()
        continuation?.resume()
    }

    func waitUntilStarted() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if started {
                lock.unlock()
                continuation.resume()
            } else {
                startedContinuation = continuation
                lock.unlock()
            }
        }
    }

    func waitForRelease() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if released {
                lock.unlock()
                continuation.resume()
            } else {
                releaseContinuation = continuation
                lock.unlock()
            }
        }
    }

    func open() {
        lock.lock()
        released = true
        let continuation = releaseContinuation
        releaseContinuation = nil
        lock.unlock()
        continuation?.resume()
    }
}

/// Thread-safe 1-based call counter for injected async handlers.
final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

/// Lets a `@Sendable` progress callback cancel the task that is running it.
final class CancelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable () -> Void)?
    private var cancelled = false

    func set(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        self.handler = handler
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { handler() }
    }

    func cancel() {
        lock.lock()
        let handler = self.handler
        if handler == nil { cancelled = true }
        lock.unlock()
        handler?()
    }
}
