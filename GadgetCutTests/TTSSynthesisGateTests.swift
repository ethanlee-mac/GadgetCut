import XCTest
@testable import GadgetCut

/// The sidecar accepts one request at a time. The gate must keep preview and
/// export bursts from overlapping even though `TTSService` is a reentrant actor.
final class TTSSynthesisGateTests: XCTestCase {
    func testGateAllowsOnlyOneHolderAtATime() async {
        let gate = TTSSynthesisGate()
        let counter = ActivityCounter()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    await gate.acquire()
                    await counter.enter()
                    try? await Task.sleep(nanoseconds: 10_000_000)
                    await counter.leave()
                    await gate.release()
                }
            }
        }

        let (peak, completed) = await counter.snapshot()
        XCTAssertEqual(peak, 1, "two synthesis requests overlapped")
        XCTAssertEqual(completed, 8)
    }

    func testReleaseWithoutWaitersCanBeReacquired() async {
        let gate = TTSSynthesisGate()
        await gate.acquire()
        await gate.release()
        await gate.acquire()
        await gate.release()
    }
}

private actor ActivityCounter {
    private var active = 0
    private var peak = 0
    private var completed = 0

    func enter() {
        active += 1
        peak = max(peak, active)
    }

    func leave() {
        active -= 1
        completed += 1
    }

    func snapshot() -> (Int, Int) {
        (peak, completed)
    }
}
