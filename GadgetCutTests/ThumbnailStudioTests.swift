import AppKit
import XCTest
@testable import GadgetCut

/// Covers the thumbnail studio data model and the shared renderer that Export
/// uses, so a saved design always produces a 1080×1920 poster.
final class ThumbnailStudioTests: XCTestCase {
    func testDefaultSetUsesProductDataForThreeVariants() {
        let designs = ThumbnailDesign.defaultSet(
            title: "ASOMETECH 140W Charging Station",
            hook: "This is only $46?",
            price: "USD 46.10",
            features: ["140W total output", "Eight ports in one brick"],
            brand: "ASOMETECH",
            backgroundPath: "/tmp/hero.jpg",
            newLabel: "NEW",
            dealLabel: "BEST DEAL",
            pickLabel: "ASOMETECH"
        )

        XCTAssertEqual(designs.count, 3)
        XCTAssertEqual(designs[0].headline, "ASOMETECH 140W Charging Station")
        XCTAssertEqual(designs[1].headline, "This is only $46?")
        XCTAssertEqual(designs[2].headline, "140W total output")
        XCTAssertEqual(designs.map(\.priceText), ["USD 46.10", "USD 46.10", "USD 46.10"])
        XCTAssertEqual(designs[0].labelText, "NEW")
        XCTAssertEqual(designs[1].labelText, "ASOMETECH")
        XCTAssertEqual(designs[2].labelText, "BEST DEAL")
        XCTAssertTrue(designs.allSatisfy { $0.backgroundPath == "/tmp/hero.jpg" })
    }

    func testDefaultSetFallsBackWhenProductIsEmpty() {
        let designs = ThumbnailDesign.defaultSet(
            title: "   ",
            hook: "  ",
            price: "",
            features: [],
            brand: "",
            backgroundPath: nil,
            newLabel: "NEW",
            dealLabel: "BEST DEAL",
            pickLabel: ""
        )

        XCTAssertEqual(designs.map(\.headline), ["GadgetCut", "GadgetCut", "GadgetCut"])
        XCTAssertEqual(designs[1].labelText, "", "empty pick label stays empty rather than inventing a brand")
        XCTAssertTrue(designs.allSatisfy { $0.backgroundPath == nil })
    }

    func testDefaultSetCollapsesWhitespaceAndLimitsHeadlines() {
        let longTitle = String(repeating: "a", count: 90)
        let designs = ThumbnailDesign.defaultSet(
            title: "  Foldable   stand \n with  two heights ",
            hook: longTitle,
            price: " $20 ",
            features: ["  "],
            brand: "B",
            backgroundPath: nil,
            newLabel: "",
            dealLabel: "",
            pickLabel: ""
        )

        XCTAssertEqual(designs[0].headline, "Foldable stand with two heights")
        XCTAssertEqual(designs[1].headline.count, 61, "80-char hook keeps 60 plus an ellipsis")
        XCTAssertTrue(designs[1].headline.hasSuffix("…"))
        XCTAssertEqual(designs[2].headline, "Foldable stand with two heights")
        XCTAssertEqual(designs[0].priceText, " $20 ", "the studio leaves price formatting to the source string")
    }

    func testLayerCoordinatesAndFrameScaleClamp() {
        XCTAssertEqual(
            ThumbnailPoint(x: -0.4, y: 1.8).clamped,
            ThumbnailPoint(x: 0.04, y: 0.96)
        )

        var design = ThumbnailDesign()
        design.frameScale = 5
        XCTAssertEqual(design.clampedFrameScale, 1.4)
        design.frameScale = 0.1
        XCTAssertEqual(design.clampedFrameScale, 0.5)
        design.frameScale = 1.0
        XCTAssertEqual(design.clampedFrameScale, 1.0)
    }

    func testProjectRoundTripKeepsDesigns() throws {
        var project = Project(title: "Station", products: [], scenes: [])
        project.thumbnailDesigns = ThumbnailDesign.defaultSet(
            title: "Station",
            hook: "Hook",
            price: "$46",
            features: ["140W"],
            brand: "B",
            backgroundPath: nil,
            newLabel: "NEW",
            dealLabel: "DEAL",
            pickLabel: "PICK"
        )

        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertEqual(decoded.thumbnailDesigns, project.thumbnailDesigns)
    }

    func testProjectWithoutDesignsStillDecodes() throws {
        let project = Project(title: "Legacy", products: [], scenes: [])
        let data = try JSONEncoder().encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "thumbnailDesigns")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(Project.self, from: legacy)
        XCTAssertNil(decoded.thumbnailDesigns, "older projects keep the hook-still export fallback")
    }

    func testComposerRendersPosterAtRequestedSize() throws {
        var design = ThumbnailDesign()
        design.headline = "This is only $46?"
        design.priceText = "USD 46.10"
        design.labelText = "BEST DEAL"

        let preview = try XCTUnwrap(
            ThumbnailComposer.cgImage(for: design, size: CGSize(width: 270, height: 480))
        )
        XCTAssertEqual(preview.width, 270)
        XCTAssertEqual(preview.height, 480)

        let png = try XCTUnwrap(ThumbnailComposer.pngData(for: design))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual(rep.pixelsWide, 1080)
        XCTAssertEqual(rep.pixelsHigh, 1920)
    }

    func testComposerRendersEmptyDesign() throws {
        let png = try XCTUnwrap(ThumbnailComposer.pngData(for: ThumbnailDesign()))
        XCTAssertGreaterThan(png.count, 1_000, "background gradient should still paint")
    }
}
