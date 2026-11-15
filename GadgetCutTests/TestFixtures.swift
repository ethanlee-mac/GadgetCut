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
