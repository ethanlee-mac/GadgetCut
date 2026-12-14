import Foundation

// MARK: - TimelineBuilder

/// Single source of truth for scene order and time ranges.
/// Preview and export both read this timeline; TTS later replaces estimated durations.
enum TimelineBuilder {
    static func build(scenes: [Scene], fps: Int = 30) -> Timeline {
        var cursor = 0.0
        var timed: [TimedScene] = []
        for (index, scene) in scenes.enumerated() {
            let raw = max(scene.duration, 0.8)
            let snapped = snap(raw, fps: fps)
            let start = snap(cursor, fps: fps)
            timed.append(TimedScene(scene: scene, start: start, end: start + snapped))
            cursor = start + snapped
            _ = index
        }
        return Timeline(scenes: timed, totalDuration: snap(cursor, fps: fps), fps: fps)
    }

    static func snap(_ value: Double, fps: Int) -> Double {
        let frame = 1.0 / Double(fps)
        return (value / frame).rounded() * frame
    }

    static func timecode(_ seconds: Double) -> String {
        let total = max(seconds, 0)
        let minutes = Int(total) / 60
        let secs = Int(total) % 60
        let tenths = Int((total - floor(total)) * 10)
        if minutes > 0 {
            return String(format: "%02d:%02d.%d", minutes, secs, tenths)
        }
        return String(format: "%02d.%d", secs, tenths)
    }
}

// MARK: - SceneFactory

enum SceneFactory {
    static func scenes(from draft: ScriptDraft, product: Product) -> [Scene] {
        let images = product.media.filter { $0.kind == .image }
        let videos = product.media.filter { $0.kind == .video }
        var scenes: [Scene] = []
        for (index, item) in draft.scenes.enumerated() {
            var mediaID = images.isEmpty ? nil : images[index % images.count].id
            if item.visual?.lowercased().contains("broll") == true || item.visual?.lowercased().contains("video") == true {
                mediaID = videos.first?.id ?? mediaID
            }
            let text = NarrationText.cap(item.text, limit: 140)
            var scene = Scene(
                productID: product.id,
                kind: item.role == .proof ? .feature : item.kind,
                text: text,
                subtitle: NarrationText.caption(for: text),
                keyword: item.keyword,
                mediaID: mediaID,
                duration: 4.0
            )
            scene.role = item.role
            scene.duration = scene.estimatedDuration
            // hook/price land with a quick push; long feature beats use a slow
            // Ken Burns so the photo does not sit perfectly still for seconds.
            switch scene.effectiveRole {
            case .hook, .price:
                scene.motion = .punchIn
            case .feature, .proof:
                scene.motion = scene.duration < 3.0 ? .punchIn : .kenBurns
            case .cta, .intro, .outro:
                scene.motion = .kenBurns
            }
            scene.transition = transition(for: scene.effectiveRole, index: index)
            scenes.append(scene)
        }
        BrollPlanner.apply(to: &scenes, product: product)
        return scenes
    }

    /// Transition rhythm. Cards fade, feature beats alternate a soft dissolve
    /// with a hard cut so a run of photo scenes does not read as one long
    /// dissolve, and the price beat always lands on a dissolve.
    static func transition(for role: SceneRole, index: Int) -> TransitionKind {
        switch role {
        case .hook, .cta, .intro, .outro:
            return .fade
        case .price:
            return .crossDissolve
        case .feature, .proof:
            return index.isMultiple(of: 2) ? .crossDissolve : .cut
        }
    }

    static func emptyScene(kind: SceneKind = .feature, product: Product?) -> Scene {
        var scene = Scene(productID: product?.id, kind: kind, text: "", keyword: nil, mediaID: product?.media.first { $0.kind == .image }?.id, duration: 3.0)
        scene.motion = .kenBurns
        return scene
    }
}
