import SwiftUI

// MARK: - RootView

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            ZStack {
                switch model.step {
                case .importStep:
                    ImportView()
                        .transition(.opacity)
                case .compose:
                    ComposeView()
                        .transition(.opacity)
                case .finish:
                    FinishView()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg)
        .overlay(alignment: .top) {
            if let banner = model.banner {
                ErrorBanner(error: banner) {
                    model.dismissBanner()
                }
                .padding(.top, 56)
                .padding(.horizontal, 18)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.step)
        .animation(.easeInOut(duration: 0.2), value: model.banner?.id)
        .overlay {
            if model.isExporting {
                ExportHUD()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.isExporting)
        .sheet(isPresented: $model.showExportSheet) {
            ExportCompleteSheet()
        }
        .sheet(isPresented: $model.showURLImport) {
            URLImportView()
                .environmentObject(model)
        }
        .task(id: model.banner?.id) {
            guard model.banner != nil else { return }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled {
                model.dismissBanner()
            }
        }
    }
}

// MARK: - Export HUD

struct ExportHUD: View {
    @EnvironmentObject private var model: AppModel

    /// Estimated time left once frame rendering starts (45% of the overall
    /// progress). The estimate is derived from the current aspect's frame rate,
    /// so it settles within the first second instead of including TTS time.
    private var exportETA: String? {
        guard model.exportProgress > 0.46,
              model.exportProgress < 0.995,
              let renderStart = model.exportRenderStartedAt else { return nil }
        let frameProgress = (model.exportProgress - 0.45) / 0.55
        guard frameProgress > 0.02 else { return nil }
        let elapsed = Date().timeIntervalSince(renderStart)
        let remaining = elapsed * (1 - frameProgress) / frameProgress
        guard remaining.isFinite, remaining >= 1 else { return nil }
        let total = Int(remaining.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Spinner(size: 13)
                    Text(model.t("export.hud.title"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(Int(model.exportProgress * 100))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.accent)
                }
                ThinProgress(value: model.exportProgress, height: 5)
                    .padding(.top, 12)
                HStack(spacing: 6) {
                    Text(model.t(model.exportMessageKey))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    if let eta = exportETA {
                        Text(model.t("export.hud.eta").replacingOccurrences(of: "{t}", with: eta))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.text2)
                    }
                }
                .padding(.top, 10)
                HStack(spacing: 6) {
                    Text(model.t("export.hud.aspect").replacingOccurrences(of: "{r}", with: model.exportAspectSummary))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                    Spacer()
                }
                .padding(.top, 6)
                HStack {
                    Spacer()
                    AppButton(
                        title: model.t("export.hud.cancel"),
                        systemName: "xmark",
                        kind: .ghost,
                        compact: true
                    ) {
                        model.cancelExport()
                    }
                }
                .padding(.top, 12)
            }
            .padding(18)
            .frame(width: 400)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.strokeStrong, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
        }
    }
}

// MARK: - Export complete sheet

struct ExportCompleteSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(Theme.success.opacity(0.14))
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.success)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.t("export.sheet.title"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(model.exportSheetMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.text2)
                }
                Spacer()
            }
            .padding(.bottom, 16)

            VStack(spacing: 6) {
                ForEach(model.exportFileURLs, id: \.self) { url in
                    HStack(spacing: 10) {
                        Image(systemName: icon(for: url))
                            .font(.system(size: 12))
                            .foregroundStyle(tint(for: url))
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangle(cornerRadius: 6).fill(tint(for: url).opacity(0.08)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(url.lastPathComponent)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(detail(for: url))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.text3)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                }
            }

            if model.exportUsedFallbackVoice {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.warning)
                        .padding(.top, 1)
                    Text(model.t("export.sheet.fallback"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.warning.opacity(0.07)))
                .padding(.top, 12)
            }

            HStack(spacing: 8) {
                Spacer()
                AppButton(title: model.t("export.sheet.close"), kind: .ghost) {
                    model.dismissExportSheet()
                }
                AppButton(title: model.t("export.sheet.reveal"), systemName: "folder", kind: .primary) {
                    model.revealExport()
                }
            }
            .padding(.top, 18)
        }
        .padding(20)
        .frame(width: 460)
        .background(Theme.bg)
    }

    private func icon(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "srt": return "captions.bubble"
        case "txt": return "doc.text"
        case "png": return "photo"
        default: return "film"
        }
    }

    private func tint(for url: URL) -> Color {
        switch url.pathExtension.lowercased() {
        case "srt": return Theme.cyan
        case "txt": return Theme.success
        case "png": return Theme.warning
        default: return Theme.cyan
        }
    }

    private func detail(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "srt":
            return model.t("export.sheet.srt")
        case "txt":
            return model.t("export.sheet.description")
        case "png":
            return model.t("export.sheet.thumbnail")
        default:
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes?[.size] as? NSNumber)?.doubleValue ?? 0
            let megabytes = size / 1_048_576
            return String(format: "MP4 · H.264/AAC · %.1f MB", megabytes)
        }
    }
}

// MARK: - Error banner

struct ErrorBanner: View {
    @EnvironmentObject private var model: AppModel
    let error: AppError
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.danger)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(error.code)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xFF9D95))
                    Text(model.t(error.messageKey))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
                if !error.detail.isEmpty {
                    Text(error.detail)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.text3)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.elevated))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.danger.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .frame(maxWidth: 640)
    }
}
