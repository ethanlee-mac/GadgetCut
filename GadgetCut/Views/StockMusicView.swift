import AVFoundation
import AppKit
import SwiftUI

// MARK: - StockMusicView

/// Searches royalty-free music and hands the chosen track to the project as
/// BGM. The app ships no music of its own: every track is fetched at runtime
/// and its license and creator are shown next to it.
struct StockMusicView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var phase: Phase = .idle
    @State private var tracks: [StockMusicService.Track] = []
    @State private var selectedID: String?
    @State private var previewPlayer: AVPlayer?
    @State private var playingID: String?
    @State private var mode: Mode = .library
    @State private var localTracks: [LocalTrack] = []

    private enum Phase: Equatable {
        case idle
        case searching
        case failed(String)
    }

    private enum Mode: Hashable {
        case library
        case catalog
    }

    /// A file already sitting in the app's music folder. Downloaded catalog
    /// tracks leave a JSON sidecar so their creator and license survive reuse.
    private struct LocalTrack: Identifiable {
        let url: URL
        let title: String
        let creator: String
        let license: String
        var duration: Double

        var id: String { url.path }

        var licenseLabel: String { license.isEmpty ? "LOCAL" : license.uppercased() }

        var durationLabel: String {
            guard duration > 0 else { return "--:--" }
            let total = Int(duration.rounded())
            return String(format: "%d:%02d", total / 60, total % 60)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            if mode == .catalog {
                searchBar
                Divider().overlay(Theme.stroke)
            } else {
                libraryBar
                Divider().overlay(Theme.stroke)
            }
            list
            Divider().overlay(Theme.stroke)
            footer
        }
        .frame(width: 620, height: 520)
        .background(Theme.bg)
        .onAppear { loadLibrary(fallbackToCatalogIfEmpty: true) }
        .onChange(of: mode) { _, _ in
            stopPreview()
            if mode == .library { loadLibrary() }
        }
        .onDisappear {
            stopPreview()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.cyan)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cyan.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.t("music.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t("music.subtitle"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text2)
            }
            Spacer()
            Picker("", selection: $mode) {
                Text(model.t("music.mode.library")).tag(Mode.library)
                Text(model.t("music.mode.catalog")).tag(Mode.catalog)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            IconButton(systemName: "xmark", help: model.t("common.cancel")) {
                dismiss()
            }
        }
        .padding(16)
    }

    // MARK: Library bar

    private var libraryBar: some View {
        HStack(spacing: 8) {
            Text(model.t("music.library.hint"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text2)
                .lineLimit(1)
            Spacer()
            AppButton(title: model.t("music.library.folder"), systemName: "folder", kind: .ghost, compact: true) {
                if let folder = try? StockMusicService.musicFolder() {
                    NSWorkspace.shared.open(folder)
                }
            }
            AppButton(title: model.t("music.library.refresh"), systemName: "arrow.clockwise", kind: .ghost, compact: true) {
                loadLibrary()
            }
        }
        .padding(12)
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField(model.t("music.placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { search() }
            AppButton(
                title: phase == .searching ? model.t("music.searching") : model.t("music.search"),
                systemName: phase == .searching ? "hourglass" : "magnifyingglass",
                kind: .primary,
                disabled: phase == .searching
            ) {
                search()
            }
            AppButton(title: model.t("music.suggestions"), kind: .ghost, compact: true) {
                query = ""
                search()
            }
        }
        .padding(12)
    }

    // MARK: List

    @ViewBuilder
    private var list: some View {
        if mode == .library {
            libraryList
        } else {
            catalogList
        }
    }

    @ViewBuilder
    private var libraryList: some View {
        if localTracks.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "music.note")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.text3)
                Text(model.t("music.library.empty"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(localTracks) { track in
                        localTrackRow(track)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    private func localTrackRow(_ track: LocalTrack) -> some View {
        HStack(spacing: 9) {
            Button {
                togglePreview(id: track.id, url: track.url)
            } label: {
                Image(systemName: playingID == track.id ? "stop.fill" : "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(playingID == track.id ? Theme.cyan : Theme.text2)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help(model.t("music.preview"))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Badge(text: track.licenseLabel, color: Theme.success)
                    if !track.creator.isEmpty {
                        Text(track.creator)
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                    }
                    Text("· \(model.t("music.library.local"))")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.text3)
                }
            }
            Spacer(minLength: 6)
            Text(track.durationLabel)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
            AppButton(
                title: model.t("music.use"),
                systemName: "checkmark",
                compact: true
            ) {
                useLocal(track)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    @ViewBuilder
    private var catalogList: some View {
        if phase == .searching && tracks.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Spinner(size: 16)
                Text(model.t("music.searching"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text2)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if case .failed(let detail) = phase {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.t("music.failed"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if tracks.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "music.note")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.text3)
                Text(model.t("music.empty"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(tracks) { track in
                        trackRow(track)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    private func trackRow(_ track: StockMusicService.Track) -> some View {
        HStack(spacing: 9) {
            Button {
                togglePreview(track)
            } label: {
                Image(systemName: playingID == track.id ? "stop.fill" : "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(playingID == track.id ? Theme.cyan : Theme.text2)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help(model.t("music.preview"))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Badge(text: track.licenseLabel, color: Theme.success)
                    if !track.creator.isEmpty {
                        Text(track.creator)
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                    }
                    if !track.provider.isEmpty {
                        Text("· \(track.provider)")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.text3)
                    }
                }
            }
            Spacer(minLength: 6)
            Text(track.durationLabel)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
            AppButton(
                title: model.t("music.use"),
                systemName: "checkmark",
                compact: true,
                disabled: selectedID != nil && selectedID != track.id
            ) {
                use(track)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(selectedID == track.id ? Theme.accent.opacity(0.12) : Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(selectedID == track.id ? Theme.accent.opacity(0.4) : Theme.stroke, lineWidth: 1)
        )
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.t(mode == .library ? "music.library.note" : "music.licenseNote"))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.text3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            AppButton(title: model.t("common.cancel"), kind: .ghost) {
                dismiss()
            }
        }
        .padding(14)
    }

    // MARK: Actions

    private func search() {
        phase = .searching
        Task { @MainActor in
            do {
                let results = try await StockMusicService().search(query: query)
                tracks = results
                phase = .idle
                model.logger.info("Audio", "music catalog · \(results.count) tracks for \"\(query)\"")
            } catch {
                phase = .failed((error as? AppError)?.detail ?? error.localizedDescription)
                model.logger.warn("Audio", "music search failed: \(error.localizedDescription)")
            }
        }
    }

    private func loadLibrary(fallbackToCatalogIfEmpty: Bool = false) {
        let folder: URL
        do {
            folder = try StockMusicService.musicFolder()
        } catch {
            localTracks = []
            model.logger.warn("Audio", "music library folder failed: \(error.localizedDescription)")
            return
        }
        let audioExtensions: Set<String> = ["mp3", "wav", "m4a", "aac", "aiff", "aif", "flac", "caf", "ogg"]
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? [])
            .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        Task { @MainActor in
            var items: [LocalTrack] = []
            for url in files {
                let meta = StockMusicService.sidecar(for: url)
                let asset = AVURLAsset(url: url)
                let loaded = try? await asset.load(.duration).seconds
                let duration = loaded?.isFinite == true ? loaded! : 0
                let metaTitle = meta?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                items.append(LocalTrack(
                    url: url,
                    title: metaTitle.isEmpty ? url.deletingPathExtension().lastPathComponent : metaTitle,
                    creator: meta?.creator ?? "",
                    license: meta?.license ?? "",
                    duration: duration
                ))
            }
            guard !Task.isCancelled else { return }
            localTracks = items
            if items.isEmpty, fallbackToCatalogIfEmpty, mode == .library {
                mode = .catalog
            }
        }
    }

    private func useLocal(_ track: LocalTrack) {
        model.setBGM(BGMRef(
            path: track.url.path,
            title: track.title,
            creator: track.creator,
            license: track.license
        ))
        model.logger.info("Audio", "BGM set from library · \(track.title)")
        dismiss()
    }

    private func stopPreview() {
        previewPlayer?.pause()
        previewPlayer = nil
        playingID = nil
    }

    private func togglePreview(id: String, url: URL) {
        if playingID == id {
            stopPreview()
            return
        }
        stopPreview()
        let player = AVPlayer(url: url)
        previewPlayer = player
        playingID = id
        player.play()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if playingID == id {
                stopPreview()
            }
        }
    }

    private func togglePreview(_ track: StockMusicService.Track) {
        if playingID == track.id {
            stopPreview()
            return
        }
        stopPreview()
        guard let url = URL(string: track.streamURL) else { return }
        let player = AVPlayer(url: url)
        previewPlayer = player
        playingID = track.id
        player.play()
        Task { @MainActor in
            // Previews stream from the catalog: stop after 20 s so the row
            // button resets and a long track doesn't play on in the sheet.
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if playingID == track.id {
                previewPlayer?.pause()
                previewPlayer = nil
                playingID = nil
            }
        }
    }

    private func use(_ track: StockMusicService.Track) {
        selectedID = track.id
        Task { @MainActor in
            do {
                let localURL = try await StockMusicService().download(track)
                model.setBGM(BGMRef(
                    path: localURL.path,
                    title: track.title,
                    creator: track.creator,
                    license: track.licenseLabel
                ))
                model.logger.info("Audio", "BGM set · \(track.title) · \(track.licenseLabel)")
                dismiss()
            } catch {
                phase = .failed((error as? AppError)?.detail ?? error.localizedDescription)
                selectedID = nil
                model.logger.warn("Audio", "music download failed: \(error.localizedDescription)")
            }
        }
    }
}
