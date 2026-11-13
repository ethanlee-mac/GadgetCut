import XCTest
@testable import GadgetCut

/// Guards the invariant behind the macOS 26 CoreText crash: preview and export
/// must never draw at the same time. The crash itself is a CoreText abort, so a
/// direct concurrency regression test would kill the test runner; this verifies
/// the serialization contract instead.
final class RenderGateTests: XCTestCase {
    func testSynchronizedWorkNeverOverlaps() {
        let probe = Probe()
        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            RenderGate.synchronized {
                probe.enter()
                usleep(300)
                probe.leave()
            }
        }
        XCTAssertEqual(probe.overlaps, 0)
        XCTAssertEqual(probe.entries, 64)
    }

    func testSynchronizedIsReentrant() {
        var reachedInner = false
        RenderGate.synchronized {
            RenderGate.synchronized {
                reachedInner = true
            }
        }
        XCTAssertTrue(reachedInner)
    }

    private final class Probe {
        private let lock = NSLock()
        private var inside = false
        private(set) var overlaps = 0
        private(set) var entries = 0

        func enter() {
            lock.lock()
            entries += 1
            if inside { overlaps += 1 }
            inside = true
            lock.unlock()
        }

        func leave() {
            lock.lock()
            inside = false
            lock.unlock()
        }
    }
}
