import AVKit
import AppKit
import SwiftUI

// MARK: - Preview target

/// The grid only holds thumbnails, so a card asks for the full-size look by
/// id. Holding the id (not the asset) keeps the sheet live while downloads,
/// probes or selection toggles update the media.
struct MediaPreviewTarget: Identifiable {
    let id: UUID
}

// MARK: - MediaPreviewSheet

struct MediaPreviewSheet: View {
    @ObservedObject var model: AppModel
    let assetID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var showsActualSize = false

    private var asset: MediaAsset? {
        model.project?.products.lazy.flatMap(\.media).first { $0.id == assetID }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.stroke).frame(height: 1)
            content
            Rectangle().fill(Theme.stroke).frame(height: 1)
            footer
        }
        .frame(minWidth: 680, idealWidth: 980, minHeight: 460, idealHeight: 660)
        .background(Theme.surface)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: asset?.kind == .video ? "film" : "photo")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.text2)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset?.displayName ?? "")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let asset {
                    HStack(spacing: 6) {
                        Text(asset.kind == .video ? model.t("import.media.videos") : model.t("import.media.images"))
                        if asset.pixelWidth > 0 {
                            Text("·")
                            Text("\(asset.pixelWidth)×\(asset.pixelHeight)")
                        }
                        if asset.kind == .video, asset.duration > 0 {
                            Text("·")
                            Text(asset.durationText)
                        }
                        if let size = fileSize(asset) {
                            Text("·")
                            Text(size)
                        }
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                }
            }
            Spacer(minLength: 12)
            IconButton(systemName: "xmark", help: model.t("preview.close")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        ZStack {
            Theme.canvas
            if let asset {
                switch asset.kind {
                case .video:
                    if let url = asset.fileURL, FileManager.default.fileExists(atPath: url.path) {
                        VideoPlayerPreview(url: url)
                    } else {
                        unavailable
                    }
                case .image:
                    if let image = model.mediaLibrary.image(for: asset) {
                        imagePreview(image, asset: asset)
                    } else {
                        unavailable
                    }
                }
            } else {
                unavailable
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func imagePreview(_ image: NSImage, asset: MediaAsset) -> some View {
        GeometryReader { proxy in
            if showsActualSize {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(
                            width: CGFloat(max(asset.pixelWidth, 1)),
                            height: CGFloat(max(asset.pixelHeight, 1))
                        )
                        .padding(16)
                }
            } else {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .padding(16)
                    .contentShape(Rectangle())
                    .onTapGesture { showsActualSize = true }
                    .help(model.t("preview.clickToZoom"))
            }
        }
    }

    private var unavailable: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 22))
                .foregroundStyle(Theme.text3)
            Text(model.t("preview.unavailable"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.text2)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if let asset {
                AppButton(
                    title: model.t(asset.isSelected ? "preview.unuse" : "preview.use"),
                    systemName: asset.isSelected ? "checkmark.circle.fill" : "circle",
                    kind: asset.isSelected ? .ghost : .primary,
                    compact: true
                ) {
                    model.toggleMedia(asset.id)
                }
                if asset.kind == .image {
                    AppButton(
                        title: model.t(showsActualSize ? "preview.fit" : "preview.actual"),
                        systemName: showsActualSize ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        kind: .ghost,
                        compact: true
                    ) {
                        showsActualSize.toggle()
                    }
                }
                AppButton(title: model.t("preview.reveal"), systemName: "folder", kind: .ghost, compact: true) {
                    reveal(asset)
                }
                .disabled(asset.fileURL == nil)
            }
            Spacer()
            Text(model.t("preview.hint"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: Helpers

    private func reveal(_ asset: MediaAsset) {
        guard let url = asset.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func fileSize(_ asset: MediaAsset) -> String? {
        guard let url = asset.fileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let bytes = values.fileSize, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

// MARK: - VideoPlayerPreview

/// `AVPlayerView` keeps the familiar macOS scrubbing controls, which a plain
/// `VideoPlayer` does not offer. The player is released when the sheet closes
/// so playback never keeps the file (or the CPU) busy in the background.
private struct VideoPlayerPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.player = AVPlayer(url: url)
        view.player?.play()
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        let current = (nsView.player?.currentItem?.asset as? AVURLAsset)?.url
        guard current != url else { return }
        nsView.player?.pause()
        nsView.player = AVPlayer(url: url)
        nsView.player?.play()
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: ()) {
        nsView.player?.pause()
        nsView.player = nil
    }
}
