import Foundation

// MARK: - SceneMediaSync

/// Keeps the media side of a scene alive across a round trip to the import
/// screen. The import step only exists to pick sources, so coming back must not
/// undo a media choice or a trim, and a scene whose source was unchecked has to
/// fall back to something that is still selected instead of rendering black.
enum SceneMediaSync {

    /// Scenes whose chosen media disappeared or was unchecked are re-pointed at
    /// a selected source of the same product. Everything else is left alone.
    static func resync(scenes: [Scene], products: [Product]) -> [Scene] {
        var cursors: [UUID: Int] = [:]
        return scenes.map { scene in
            let product = self.product(for: scene, products: products)
            guard let product else { return scene }
            var copy = scene
            if let id = scene.mediaID, isValid(id, in: product) {
                return copy
            }
            guard let fallback = fallbackMedia(for: scene, product: product, cursor: &cursors) else {
                copy.mediaID = nil
                copy.mediaStart = nil
                return copy
            }
            if fallback.kind != .video {
                copy.mediaStart = nil
            }
            copy.mediaID = fallback.id
            return copy
        }
    }

    /// Carries the non-textual edits of the previous take onto a freshly
    /// generated script: the chosen source, the trim offset and the hero size.
    /// Narration, keywords and layout always come from the new draft.
    static func merge(fresh: [Scene], previous: [Scene], products: [Product]) -> [Scene] {
        guard !previous.isEmpty else { return resync(scenes: fresh, products: products) }
        var used = Set<UUID>()
        let merged = fresh.map { scene -> Scene in
            guard let old = match(scene, in: previous, used: used) else { return scene }
            used.insert(old.id)
            var copy = scene
            
            // Keep the manually picked media, but only while it is still a
            // selected source of the same product.
            let product = self.product(for: scene, products: products)
            if let id = old.mediaID,
               let product,
               isValid(id, in: product) {
                copy.mediaID = id
                copy.mediaStart = old.mediaStart
            }
            if let scale = old.imageScale {
                copy.imageScale = scale
            }
            if let fills = old.fillsFrame {
                copy.fillsFrame = fills
            }
            return copy
        }
        return resync(scenes: merged, products: products)
    }

    // MARK: Helpers

    private static func product(for scene: Scene, products: [Product]) -> Product? {
        if let id = scene.productID, let match = products.first(where: { $0.id == id }) {
            return match
        }
        return products.first
    }

    private static func isValid(_ mediaID: UUID, in product: Product) -> Bool {
        guard let asset = product.media.first(where: { $0.id == mediaID }) else { return false }
        return asset.isSelected && asset.status != .failed
    }

    private static func fallbackMedia(
        for scene: Scene,
        product: Product,
        cursor: inout [UUID: Int]
    ) -> MediaAsset? {
        let videos = product.selectedVideos.filter { $0.status == .ready }
        let images = product.selectedImages.filter { $0.status == .ready }
        // A trim offset only exists on footage, so that scene stays on video.
        if scene.mediaStart != nil, let video = videos.first { return video }
        let pool = images.isEmpty ? videos : images
        guard !pool.isEmpty else { return nil }
        let index = cursor[product.id, default: 0]
        cursor[product.id] = index + 1
        return pool[index % pool.count]
    }

    /// Old counterparts are matched product-by-product and role-by-role first,
    /// so a regenerated script keeps every scene's own media instead of handing
    /// the hook's video to the price beat.
    private static func match(_ scene: Scene, in previous: [Scene], used: Set<UUID>) -> Scene? {
        let candidates = previous.filter { !used.contains($0.id) }
        let sameProduct = candidates.filter { $0.productID == scene.productID || scene.productID == nil }
        let pool = sameProduct.isEmpty ? candidates : sameProduct
        if let exact = pool.first(where: { $0.effectiveRole == scene.effectiveRole }) {
            return exact
        }
        return pool.first(where: { $0.kind == scene.kind })
    }
}
