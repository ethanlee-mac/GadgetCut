import SwiftUI

// MARK: - URLImportView

/// Imports a product straight from its web page. The page is opened in an
/// off-screen web view, and the extracted fields are shown for a quick look
/// before they enter the regular import pipeline.
struct URLImportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var phase: Phase = .idle
    @State private var extracted: ProductPageExtractor.Extracted?

    private enum Phase: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            mainContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider().overlay(Theme.stroke)
            footer
        }
        .frame(width: 560, height: 520)
        .background(Theme.bg)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.cyan)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cyan.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.t("import.url.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t("import.url.subtitle"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.text2)
            }
            Spacer()
            IconButton(systemName: "xmark", help: model.t("common.cancel")) {
                dismiss()
            }
        }
        .padding(16)
    }

    // MARK: Content

    @ViewBuilder
    private var mainContent: some View {
        switch phase {
        case .idle:
            idleView
        case .loading:
            loadingView
        case .ready:
            resultView
        case .failed(let message):
            failedView(message)
        }
    }

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(model.t("import.url.placeholder"), text: $urlText)
                .textFieldStyle(.roundedBorder)
                .onSubmit { startExtraction() }
            Hint(text: model.t("import.url.hint"), size: 9.5)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: model.t("import.url.sourceLabel"))
                Text(model.t("import.url.sourceHint"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.text3)
            }
            .padding(.top, 4)
            Spacer()
        }
        .padding(16)
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            Spacer()
            Spinner(size: 18)
            Text(model.t("import.url.loading"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.text)
            Text(model.t("import.url.loadingHint"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(16)
    }

    private func failedView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.t("import.url.failed"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(message)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.warning.opacity(0.08)))
            Text(model.t("import.url.failedHint"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.text3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(16)
    }

    private var resultView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let extracted {
                    factRow(model.t("import.url.field.title"), value: extracted.title)
                    factRow(model.t("import.url.field.price"), value: extracted.priceText.isEmpty ? "—" : extracted.priceText)
                    factRow(model.t("import.url.field.brand"), value: extracted.brand.isEmpty ? "—" : extracted.brand)
                    factRow(model.t("import.url.field.market"), value: extracted.marketplace.isEmpty ? "—" : extracted.marketplace)
                    factRow(
                        model.t("import.url.field.media"),
                        value: model.t("import.url.field.mediaValue")
                            .replacingOccurrences(of: "{i}", with: "\(extracted.images.count)")
                            .replacingOccurrences(of: "{v}", with: "\(extracted.videos.count)")
                    )
                    if !extracted.description.isEmpty {
                        Text(extracted.description)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(3)
                    }
                }
            }
            .padding(16)
        }
    }

    private func factRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Theme.text3)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if case .ready = phase {
                AppButton(title: model.t("import.url.again"), systemName: "arrow.clockwise", kind: .ghost) {
                    phase = .idle
                }
            }
            Spacer()
            AppButton(title: model.t("common.cancel"), kind: .ghost) {
                dismiss()
            }
            switch phase {
            case .ready:
                AppButton(title: model.t("import.url.apply"), systemName: "square.and.arrow.down", kind: .primary) {
                    applyExtraction()
                }
            default:
                AppButton(
                    title: model.t("import.url.fetch"),
                    systemName: "arrow.down.doc",
                    kind: .primary,
                    disabled: urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || phase == .loading
                ) {
                    startExtraction()
                }
            }
        }
        .padding(14)
    }

    // MARK: Actions

    private func startExtraction() {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme, scheme.hasPrefix("http") else {
            phase = .failed(model.t("import.url.invalidURL"))
            return
        }
        phase = .loading
        Task { @MainActor in
            do {
                let page = try await ProductPageLoader.load(url: url)
                let result = ProductPageExtractor.parse(
                    html: page.html,
                    pageURL: url.absoluteString,
                    images: page.images,
                    videos: page.videos
                )
                extracted = result
                phase = .ready
                DebugLogger.shared.info("Import", "URL extraction · \(result.images.count) images · \(result.videos.count) videos")
            } catch {
                let detail = (error as? AppError)?.detail ?? error.localizedDescription
                phase = .failed(detail)
                DebugLogger.shared.error("Import", "URL extraction failed: \(detail)")
            }
        }
    }

    private func applyExtraction() {
        guard let extracted else { return }
        let payload = ProductPageExtractor.payload(from: extracted)
        dismiss()
        model.importPayload(payload, name: extracted.title.isEmpty ? extracted.sourceURL : extracted.title)
    }
}
