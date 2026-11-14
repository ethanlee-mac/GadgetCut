import Foundation

// MARK: - BrollPlanner

/// Places the product's own video clips into feature scenes so a stills-only
/// script still gets motion. Each scene starts at a different point in the
/// source video: replaying the first three seconds on every cut looks like a
/// loop, so the slots are spread across the available tail.
enum BrollPlanner {
    static let maxVideoScenes = 3

    struct Assignment: Equatable {
        var sceneID: UUID
        var mediaID: UUID
        var mediaStart: Double
    }

    /// Product videos that can actually be cut into a scene. Pending or broken
    /// downloads and clips shorter than half a second are skipped.
    static func videos(in product: Product) -> [MediaAsset] {
        product.media.filter {
            $0.kind == .video && $0.status == .ready && $0.duration > 0.5
        }
    }

    /// Returns the assignments without mutating, which keeps the planner easy
    /// to test and lets callers decide whether to apply them.
    static func assignments(
        scenes: [Scene],
        product: Product,
        maxScenes: Int = BrollPlanner.maxVideoScenes
    ) -> [Assignment] {
        let videos = videos(in: product)
        guard !videos.isEmpty, maxScenes > 0 else { return [] }
        let videoByID = Dictionary(uniqueKeysWithValues: videos.map { ($0.id, $0) })

        var result: [Assignment] = []
        var slot = 0
        for scene in scenes where scene.kind == .feature {
            guard slot < maxScenes else { break }
            let explicit = scene.mediaID.flatMap { videoByID[$0] }
            let video = explicit ?? videos[slot % videos.count]
            result.append(Assignment(
                sceneID: scene.id,
                mediaID: video.id,
                mediaStart: startOffset(slot: slot, video: video, sceneDuration: scene.duration)
            ))
            slot += 1
        }
        return result
    }

    /// Applies the plan in place and returns how many scenes changed.
    @discardableResult
    static func apply(
        to scenes: inout [Scene],
        product: Product,
        maxScenes: Int = BrollPlanner.maxVideoScenes
    ) -> Int {
        let plan = assignments(scenes: scenes, product: product, maxScenes: maxScenes)
        return apply(plan: plan, to: &scenes)
    }

    /// Roundup variant: each product only fills its own scenes. Scenes without
    /// a product id belong to the first product, which keeps older project
    /// files (written before `productID` was populated) working.
    @discardableResult
    static func apply(
        to scenes: inout [Scene],
        products: [Product],
        maxScenes: Int = BrollPlanner.maxVideoScenes
    ) -> Int {
        guard !products.isEmpty else { return 0 }
        var changed = 0
        for (productIndex, product) in products.enumerated() {
            var indices = scenes.indices.filter { scenes[$0].productID == product.id }
            if productIndex == 0 {
                indices += scenes.indices.filter { scenes[$0].productID == nil }
            }
            guard !indices.isEmpty else { continue }
            let subset = indices.map { scenes[$0] }
            let plan = assignments(scenes: subset, product: product, maxScenes: maxScenes)
            guard !plan.isEmpty else { continue }
            let indexByID = Dictionary(uniqueKeysWithValues: indices.map { (scenes[$0].id, $0) })
            changed += apply(plan: plan, to: &scenes, indexByID: indexByID)
        }
        return changed
    }

    private static func apply(plan: [Assignment], to scenes: inout [Scene]) -> Int {
        let indexByID = Dictionary(uniqueKeysWithValues: scenes.enumerated().map { ($0.element.id, $0.offset) })
        return apply(plan: plan, to: &scenes, indexByID: indexByID)
    }

    private static func apply(
        plan: [Assignment],
        to scenes: inout [Scene],
        indexByID: [UUID: Int]
    ) -> Int {
        var changed = 0
        for item in plan {
            guard let index = indexByID[item.sceneID] else { continue }
            if scenes[index].mediaID != item.mediaID
                || abs(scenes[index].mediaStartValue - item.mediaStart) > 0.001 {
                changed += 1
            }
            scenes[index].mediaID = item.mediaID
            scenes[index].mediaStart = item.mediaStart
        }
        return changed
    }

    /// Slot 0 starts at the beginning; later slots use 35% and 65% of the
    /// remaining tail so a 45s clip does not repeat the same intro.
    static func startOffset(slot: Int, video: MediaAsset, sceneDuration: Double) -> Double {
        guard video.duration > sceneDuration + 0.25 else { return 0 }
        let usable = max(0, video.duration - sceneDuration - 0.1)
        let fractions = [0.0, 0.35, 0.65]
        let fraction = fractions[slot % fractions.count]
        return (usable * fraction).rounded(toPlaces: 2)
    }
}