import CoreGraphics
import XCTest
@testable import GadgetCut

/// The safe-zone guide is driven by the settings slider. These tests pin the
/// design defaults so the guide still starts where DESIGN.md says.
final class AspectTests: XCTestCase {
    func testDefaultSafeZoneMatchesDesignValues() {
        let wide = Aspect.landscape.safeZone(inset: 0.06)
        XCTAssertEqual(wide.minX, 0.06, accuracy: 0.0001)
        XCTAssertEqual(wide.minY, 0.06, accuracy: 0.0001)
        XCTAssertEqual(wide.width, 0.88, accuracy: 0.0001)
        XCTAssertEqual(wide.height, 0.88, accuracy: 0.0001)

        let tall = Aspect.portrait.safeZone(inset: 0.06)
        XCTAssertEqual(tall.minX, 0.07, accuracy: 0.0001)
        XCTAssertEqual(tall.minY, 0.10, accuracy: 0.0001)
        XCTAssertEqual(tall.width, 0.86, accuracy: 0.0001)
        XCTAssertEqual(tall.height, 0.80, accuracy: 0.0001)
    }

    func testSafeZoneFollowsSettingsInset() {
        let wide = Aspect.landscape.safeZone(inset: 0.10)
        XCTAssertEqual(wide.minX, 0.10, accuracy: 0.0001)
        XCTAssertEqual(wide.width, 0.80, accuracy: 0.0001)

        let tall = Aspect.portrait.safeZone(inset: 0.10)
        XCTAssertEqual(tall.minX, 0.11, accuracy: 0.0001)
        XCTAssertEqual(tall.minY, 0.14, accuracy: 0.0001)
        XCTAssertEqual(tall.width, 0.78, accuracy: 0.0001)
        XCTAssertEqual(tall.height, 0.72, accuracy: 0.0001)
    }

    func testSafeZoneClampsOutOfRangeInset() {
        XCTAssertEqual(Aspect.landscape.safeZone(inset: 0), Aspect.landscape.safeZone(inset: 0.02))
        XCTAssertEqual(Aspect.landscape.safeZone(inset: 1), Aspect.landscape.safeZone(inset: 0.12))
    }

    func testSafeZoneCompatibilityDefault() {
        XCTAssertEqual(Aspect.portrait.safeZone, Aspect.portrait.safeZone(inset: 0.06))
    }
}
