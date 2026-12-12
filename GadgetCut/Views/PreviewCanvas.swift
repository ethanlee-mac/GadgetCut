import AppKit
import SwiftUI

// MARK: - PreviewCanvas

/// Shared preview stage. The picture comes from the same `FrameComposer` used by
/// export, rendered at 540p and scaled to the available size. Only the subtitle
/// selection box and drag target are SwiftUI; every pixel of the frame is drawn
/// by the deterministic composer, so preview and export cannot drift.
struct PreviewCanvas: View {
    let project: Project
    let scene: Scene
    let aspect: Aspect
    let mediaLibrary: MediaLibrary
    let localProgress: Double
    var sceneIndex: Int = 0
    var sceneCount: Int = 1
    var showGuides: Bool = false
    /// Matches the settings slider so the guide shows the same margin the
    /// user configured.
    var safeZoneInset: Double = 0.06
    var isSubtitleSelected: Bool = false
    var isEditable: Bool = true
    var language: AppLanguage = .system
    var isActive: Bool = true
    var channelName: String = ""
    var onSubtitleMove: ((SubtitlePosition) -> Void)? = nil

    @State private var dragOrigin: SubtitlePosition?
    @State private var renderer = PreviewRenderer()

    private var style: SubtitleStyle { project.subtitle.style(for: aspect) }
    private var position: SubtitlePosition { project.subtitle.position(for: aspect) }
    private var baseSize: CGSize { aspect.pixelSize }
    /// Must match `FrameComposer.drawSubtitle`: the overlay is the drag target,
    /// so it has to show the same word chunk as the composed frame beneath it.
    private var captionText: String {
        guard project.subtitle.wordByWord else { return scene.text }
        return CaptionChunker.caption(
            text: scene.text,
            progress: localProgress,
            wordsPerChunk: project.subtitle.wordsPerCaption
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / baseSize.width, proxy.size.height / baseSize.height)
            let stageSize = CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
            ZStack {
                composedStage(stageSize: stageSize)
                    .frame(width: stageSize.width, height: stageSize.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                if showGuides {
                    safeZone(scale: scale, stageSize: stageSize)
                }
                subtitleOverlay(scale: scale, stageSize: stageSize)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Color.black)
        }
        .aspectRatio(baseSize.width / baseSize.height, contentMode: .fit)
    }

    // MARK: Composed frame

    @ViewBuilder
    private func composedStage(stageSize: CGSize) -> some View {
        if let image = composedImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: stageSize.width, height: stageSize.height)
                .allowsHitTesting(false)
        } else {
            LinearGradient(colors: [Theme.elevated, Theme.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var composedImage: NSImage? {
        guard isActive else { return nil }
        return renderer.image(
            project: project,
            scene: scene,
            aspect: aspect,
            language: language,
            sceneIndex: sceneIndex,
            sceneCount: sceneCount,
            progress: localProgress,
            channelName: channelName
        )
    }

    // MARK: Subtitle interaction

    @ViewBuilder
    private func subtitleOverlay(scale: CGFloat, stageSize: CGSize) -> some View {
        if isActive, scene.kind != .intro, scene.kind != .outro,
           let output = SubtitleRenderer.shared.render(
               text: captionText,
               keyword: scene.keyword,
               style: style,
               aspect: aspect
           ) {
            let width = output.size.width * scale
            let height = output.size.height * scale
            Color.clear
                .contentShape(Rectangle())
                .frame(width: width, height: height)
                .overlay {
                    if isEditable && isSubtitleSelected {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(Theme.accent, lineWidth: 1)
                            ForEach(0..<4, id: \.self) { corner in
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: 5, height: 5)
                                    .offset(
                                        x: corner % 2 == 0 ? -width / 2 : width / 2,
                                        y: corner < 2 ? -height / 2 : height / 2
                                    )
                            }
                        }
                        .frame(width: width + 6, height: height + 6)
                    }
                }
                .position(x: stageSize.width * position.x, y: stageSize.height * position.y)
                .gesture(isEditable ? dragGesture(stageSize: stageSize) : nil)
                .onHover { hovering in
                    guard isEditable else { return }
                    if hovering {
                        NSCursor.openHand.push()
                    } else {
                        NSCursor.pop()
                    }
                }
        }
    }

    private func dragGesture(stageSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                if dragOrigin == nil { dragOrigin = position }
                guard let origin = dragOrigin else { return }
                let next = SubtitlePosition(
                    x: origin.x + value.translation.width / max(stageSize.width, 1),
                    y: origin.y + value.translation.height / max(stageSize.height, 1)
                ).clamped()
                onSubtitleMove?(next)
            }
            .onEnded { _ in
                dragOrigin = nil
            }
    }

    // MARK: Guides

    private func safeZone(scale: CGFloat, stageSize: CGSize) -> some View {
        let safe = aspect.safeZone(inset: safeZoneInset)
        return RoundedRectangle(cornerRadius: 6 * scale)
            .stroke(
                Color(hex: 0x22D3EE).opacity(0.38),
                style: StrokeStyle(lineWidth: 1, dash: [5 * scale, 4 * scale])
            )
            .frame(width: stageSize.width * safe.width, height: stageSize.height * safe.height)
            .position(
                x: stageSize.width * (safe.minX + safe.width / 2),
                y: stageSize.height * (safe.minY + safe.height / 2)
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Preview renderer

/// Keeps one `FrameComposer` (and its video readers) alive across SwiftUI body
/// updates. Rebuilding per playback tick would restart decoding from the trim
/// start every frame; structural changes still rebuild, caption edits only update.
@MainActor
final class PreviewRenderer {
    private var composer: FrameComposer?
    private var signature = ""
    private var lastKey = ""
    private var lastStageKey = ""
    private var lastProject: Project?
    private var lastImage: NSImage?

    func image(
        project: Project,
        scene: Scene,
        aspect: Aspect,
        language: AppLanguage,
        sceneIndex: Int,
        sceneCount: Int,
        progress: Double,
        channelName: String = ""
    ) -> NSImage? {
        let timeline = TimelineBuilder.build(scenes: [scene])
        guard let timed = timeline.scenes.first else { return nil }
        let asset = mediaAsset(for: scene, project: project)
        let key = [
            scene.id.uuidString,
            scene.kind.rawValue,
            scene.mediaID?.uuidString ?? "-",
            String(format: "%.3f", scene.mediaStartValue),
            String(format: "%.3f", scene.imageScaleValue),
            asset?.localPath ?? "-",
            aspect.rawValue,
            language.rawValue,
            channelName,
            String(sceneIndex),
            String(sceneCount)
        ].joined(separator: "|")

        if composer == nil || key != signature {
            composer = FrameComposer(
                project: project,
                aspect: aspect,
                timeline: timeline,
                size: aspect.previewSize,
                useVideoFrames: true,
                language: language,
                channelName: channelName,
                drawsSubtitles: true,
                counterIndex: sceneIndex,
                counterCount: sceneCount
            )
            signature = key
        } else {
            composer?.update(project: project, timeline: timeline)
        }

        let clamped = min(max(progress, 0), 1)
        // SwiftUI re-evaluates this body for unrelated state (e.g. export
        // progress). Reuse the last frame unless the picture actually changed.
        let frameKey = key + "|" + String(Int((clamped * 240).rounded()))
        if frameKey == lastKey, project == lastProject, let lastImage {
            return lastImage
        }

        // Stay just inside the scene end: seeking exactly to the boundary can
        // drop the frame, which used to flash the stage empty mid-playback.
        let renderTime = min(timed.duration * clamped, max(0, timed.duration - 0.002))
        guard let composer = composer,
              let cg = composer.render(at: renderTime) else {
            // Hold the last good frame for the same scene instead of blanking
            // the stage when a decode or render fails for one tick.
            return lastStageKey == key ? lastImage : nil
        }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        lastKey = frameKey
        lastStageKey = key
        lastProject = project
        lastImage = image
        return image
    }

    private func mediaAsset(for scene: Scene, project: Project) -> MediaAsset? {
        switch scene.kind {
        case .intro:
            return project.intro
        case .outro:
            return project.outro
        default:
            if let id = scene.mediaID,
               let asset = project.product?.media.first(where: { $0.id == id }) {
                return asset
            }
            return project.product?.primaryImage
        }
    }
}

// MARK: - Mini preview

struct SubtitleMiniPreview: View {
    let aspect: Aspect
    let style: SubtitleStyle
    let position: SubtitlePosition
    let text: String
    let keyword: String?

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / aspect.pixelSize.width,
                            proxy.size.height / aspect.pixelSize.height)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1B1B26), Color(hex: 0x0A0A0F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if let output = SubtitleRenderer.shared.render(text: text, keyword: keyword, style: style, aspect: aspect) {
                    Image(nsImage: output.image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: output.size.width * scale, height: output.size.height * scale)
                        .shadow(color: .black.opacity(style.shadowOpacity), radius: style.shadowRadius * scale, y: 2 * scale)
                        .position(x: proxy.size.width * position.x, y: proxy.size.height * position.y)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        }
    }
}
