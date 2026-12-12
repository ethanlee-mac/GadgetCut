import SwiftUI

// MARK: - RootView

/// The document window. One window holds one project; the export queue and the
/// project library live in their own windows.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var app: AppState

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
        .overlay(alignment: .top) {
            if let toast = model.saveToast {
                SaveToast(text: toast)
                    .padding(.top, 56)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.saveToast)
        .overlay(alignment: .bottom) {
            // The export runs in its own window, so this window only reports
            // that it is happening.
            if let job = model.exportJob, job.state == .queued || job.state == .running {
                ExportStatusStrip(job: job)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.exportJob?.state)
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

// MARK: - Save toast

/// Short-lived confirmation shown after an explicit save.
struct SaveToast: View {
    let text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.success)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(
            Capsule(style: .continuous)
                .fill(Theme.elevated)
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Theme.success.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Export status strip

/// Non-blocking notice in the document window while its project is exported.
struct ExportStatusStrip: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var app: AppState
    @Environment(\.openWindow) private var openWindow
    let job: ExportCoordinator.Job

    var body: some View {
        HStack(spacing: 8) {
            Spinner(size: 10)
            Text(job.state == .queued
                 ? model.t("export.status.queued")
                 : model.t("export.status.running"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.text)
            ThinProgress(value: job.progress, height: 3)
                .frame(width: 120)
            AppButton(title: model.t("export.status.open"), kind: .ghost, compact: true) {
                openWindow(id: "export")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.elevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.strokeStrong, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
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
        .overlay(RoundedRectangle(cornerRadius: 10).fill(Color.clear).stroke(Theme.danger.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .frame(maxWidth: 640)
    }
}
