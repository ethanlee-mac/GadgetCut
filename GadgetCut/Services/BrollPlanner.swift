import Foundation

// MARK: - BrollPlanner

/// Cuts the product's own video clips into feature scenes.
///
/// One rule drives everything here: **a clip's footage is never replayed**.
/// Every scene takes the next unused seconds of a clip, so three feature
/// scenes in a row read as one continuous shot instead of the same intro
/// three times. The old version spread a slot's start offset over fixed
/// fractions of the tail, which on a short clip collapsed to the same
/// seconds and produced exactly that loop.
///
/// A clip is also only used when it still covers about half of the scene; a
/// take that would freeze on the last frame through most of a scene is worse
/// than a still with Ken Burns, so the planner leaves that scene on its image.
enum BrollPlanner {
    /// No artificial cap. The plan stops when every clip has been consumed,
    /// which happens long before this number in practice.
    static let maxVideoScenes = Int.max

    /// Shorter takes read as a flash, so a clip with less than this left is done.
    static let minimumTake = 0.9

    /// A take must cover at least this much of the scene. Below it the clip
    /// freezes on its last frame for most of the scene, which reads worse than
    /// a still with Ken Burns, so that scene keeps its image.
    static let coverageFloor = 0.5

    /// Existing takes closer than this still count as "already placed". This
    /// keeps re-planning idempotent while letting real overlaps from older
    /// projects be repaired.
    static let overlapTolerance = 0.5

    struct Assignment: Equatable {
        var sceneID: UUID
        var mediaID: UUID
        var mediaStart: Double
        /// Seconds of the scene the clip actually covers. Shorter than the scene
        /// when the footage ran out; the composer holds the last frame.
        var takeLength: Double
    }

    /// Product videos that can actually be cut into a scene. Pending or broken
    /// downloads and clips shorter than a usable take are skipped.
    static func videos(in product: Product) -> [MediaAsset] {
        product.media.filter {
            $0.kind == .video && $0.status == .ready && $0.duration > minimumTake
        }
    }

    /// How much source footage the product actually offers. The planner is only
    /// as good as this number, so the import screen turns it into a warning
    /// before the user spends time on a script the footage cannot support.
    struct Footage: Equatable {
        var clipCount: Int
        var totalSeconds: Double
        /// Below this the tail of a typical video falls back to stills.
        static let thinThreshold = 12.0
        var isThin: Bool { clipCount == 0 || totalSeconds < Footage.thinThreshold }
        var isMissing: Bool { clipCount == 0 }
    }

    static func footage(in product: Product) -> Footage {
        let clips = videos(in: product)
        return Footage(
            clipCount: clips.count,
            totalSeconds: clips.reduce(0) { $0 + $1.duration }
        )
    }

    /// Returns the assignments without mutating, which keeps the planner easy
    /// to test and lets callers decide whether to apply them.
    static func assignments(
        scenes: [Scene],
        product: Product,
        maxScenes: Int = BrollPlanner.maxVideoScenes
    ) -> [Assignment] {
        let clips = videos(in: product)
        guard !clips.isEmpty, maxScenes > 0 else { return [] }
        let clipByID = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0) })

        var consumed: [UUID: Double] = [:]
        var uses: [UUID: Int] = [:]
        var result: [Assignment] = []

        for scene in scenes where scene.kind == .feature {
            guard result.count < maxScenes else { break }

            if let id = scene.mediaID, let clip = clipByID[id] {
                let start = scene.clampedMediaStart(for: clip)
                let take = max(0, min(scene.duration, clip.duration - start))
                let placed = consumed[id] ?? 0
                if start >= placed - overlapTolerance {
                    // Already placed, by the user or by an earlier run.
                    consumed[id] = max(placed, start + take)
                    uses[id, default: 0] += 1
                    continue
                }
                // Older projects replayed the same seconds; plan it again below.
            }

            guard let clip = choose(scene: scene, clips: clips, consumed: consumed, uses: uses)
            else { continue }
            let start = (consumed[clip.id] ?? 0).rounded(toPlaces: 2)
            let take = min(scene.duration, clip.duration - start).rounded(toPlaces: 2)
            result.append(Assignment(
                sceneID: scene.id,
                mediaID: clip.id,
                mediaStart: start,
                takeLength: take
            ))
            consumed[clip.id] = start + take
            uses[clip.id, default: 0] += 1
        }
        return result
    }

    /// Picks the clip that still covers this scene, spreading scenes evenly so
    /// one long clip does not eat every cut while the others sit unused.
    private static func choose(
        scene: Scene,
        clips: [MediaAsset],
        consumed: [UUID: Double],
        uses: [UUID: Int]
    ) -> MediaAsset? {
        let needed = max(minimumTake, scene.duration * coverageFloor)
        var best: MediaAsset?
        var bestKey: (uses: Int, remaining: Double)?
        for clip in clips {
            let remaining = clip.duration - (consumed[clip.id] ?? 0)
            guard remaining >= needed else { continue }
            let key = (uses: uses[clip.id] ?? 0, remaining: remaining)
            if let current = bestKey {
                let better = key.uses < current.uses
                    || (key.uses == current.uses && key.remaining > current.remaining)
                if !better { continue }
            }
            bestKey = key
            best = clip
        }
        return best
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
            let before = scenes[index]
            scenes[index].mediaID = item.mediaID
            scenes[index].mediaStart = item.mediaStart
            // Ken Burns on a moving clip doubles the camera move and softens the
            // frame, so a video take is always treated as a hard cut.
            scenes[index].motion = .none
            if scenes[index].mediaID != before.mediaID
                || abs(scenes[index].mediaStartValue - before.mediaStartValue) > 0.001
                || scenes[index].motion != before.motion {
                changed += 1
            }
        }
        return changed
    }
}
