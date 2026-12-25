import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ThumbnailStudioView

/// Visual editor for the three 1080×1920 thumbnail variants. The canvas uses
/// the same `ThumbnailComposer` as Export, so what is dragged here is exactly
/// what lands next to the video.
struct ThumbnailStudioView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var designs: [ThumbnailDesign] = []
    @State private var selected = 0
    @State private var preview: NSImage?
    @State private var dragStarts: [Layer: ThumbnailPoint] = [:]

    private let canvasWidth: CGFloat = 300
    private let aspectRatio: CGFloat = 9.0 / 16.0

    private var canvasHeight: CGFloat { canvasWidth / aspectRatio }

    private enum Layer: String, CaseIterable, Hashable {
        case headline
        case price
        case label
        case frame

        var localizationKey: String { "thumbnail.studio.layer.\(rawValue)" }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            if model.project == nil {
                emptyState
            } else {
                HStack(alignment: .top, spacing: 18) {
                    variantRail
                    canvas
                    inspector
                }
                .padding(16)
                Spacer(minLength: 0)
            }
        }
        .frame(minWidth: 1010, minHeight: 690)
        .background(Theme.bg)
        .onAppear(perform: loadDesigns)
        .onChange(of: designs) { _, _ in refreshPreview() }
        // Esc, the window close button, or navigating away dismisses the sheet
        // without pressing Done. The canvas edits live in local state, so they
        // must be committed here or the preview/export keeps the old design.
        .onDisappear(perform: commit)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.t("thumbnail.studio.title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(model.t("thumbnail.studio.subtitle"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
            Button(model.t("thumbnail.studio.reset")) {
                model.resetThumbnailDesigns()
                loadDesigns()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.text2)
            Button(model.t("thumbnail.studio.done")) {
                commit()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 28))
                .foregroundStyle(Theme.text3)
            Text(model.t("thumbnail.studio.empty"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.text2)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Variants

    private var variantRail: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: model.t("thumbnail.studio.variants"))
            ForEach(Array(designs.enumerated()), id: \.element.id) { index, design in
                Button {
                    selected = index
                    refreshPreview()
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.t("thumbnail.studio.variant").replacingOccurrences(of: "{n}", with: "\(index + 1)"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(selected == index ? Theme.text : Theme.text2)
                        Text(design.headline.isEmpty ? "—" : design.headline)
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.text3)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(selected == index ? Theme.accent.opacity(0.22) : Theme.elevated)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(selected == index ? Theme.accent : Theme.stroke, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Hint(text: model.t("thumbnail.studio.dragHint"), size: 8.5)
                .frame(width: 168)
            Spacer()
        }
        .frame(width: 168, alignment: .leading)
    }

    // MARK: Canvas

    private var canvas: some View {
        VStack(spacing: 8) {
            ZStack {
                if let preview {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: canvasWidth, height: canvasHeight)
                } else {
                    Rectangle()
                        .fill(Theme.elevated)
                        .frame(width: canvasWidth, height: canvasHeight)
                }
                ForEach(Layer.allCases, id: \.self) { layer in
                    handle(for: layer)
                }
            }
            .frame(width: canvasWidth, height: canvasHeight)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
            Text(model.t("thumbnail.studio.exportSize"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
        }
        .frame(width: canvasWidth)
    }

    @ViewBuilder
    private func handle(for layer: Layer) -> some View {
        if let design = selectedDesign {
            let point = self.point(for: layer, in: design)
            HStack(spacing: 3) {
                Image(systemName: icon(for: layer))
                    .font(.system(size: 7))
                Text(model.t(layer.localizationKey))
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(Theme.accent.opacity(0.82)))
            .overlay(Capsule().stroke(.white.opacity(0.45), lineWidth: 0.5))
            .position(x: point.x * canvasWidth, y: point.y * canvasHeight)
            .gesture(dragGesture(for: layer, design: design))
            .help(model.t(layer.localizationKey))
        }
    }

    private func dragGesture(for layer: Layer, design: ThumbnailDesign) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStarts[layer] ?? point(for: layer, in: design)
                if dragStarts[layer] == nil { dragStarts[layer] = start }
                let moved = ThumbnailPoint(
                    x: start.x + Double(value.translation.width / canvasWidth),
                    y: start.y + Double(value.translation.height / canvasHeight)
                ).clamped
                setPoint(moved, for: layer)
            }
            .onEnded { _ in
                dragStarts[layer] = nil
                commit()
            }
    }

    private func point(for layer: Layer, in design: ThumbnailDesign) -> ThumbnailPoint {
        switch layer {
        case .headline: return design.headlinePoint
        case .price: return design.pricePoint
        case .label: return design.labelPoint
        case .frame: return design.framePoint
        }
    }

    private func setPoint(_ point: ThumbnailPoint, for layer: Layer) {
        guard designs.indices.contains(selected) else { return }
        switch layer {
        case .headline: designs[selected].headlinePoint = point
        case .price: designs[selected].pricePoint = point
        case .label: designs[selected].labelPoint = point
        case .frame: designs[selected].framePoint = point
        }
    }

    private func icon(for layer: Layer) -> String {
        switch layer {
        case .headline: return "textformat"
        case .price: return "tag"
        case .label: return "flag"
        case .frame: return "rectangle.dashed"
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let design = selectedDesign {
                copySection
                if let copies = model.project?.thumbnailCopy, !copies.isEmpty {
                    divider
                    gadgetcutCopySection(design: design, copies: copies)
                }
                divider
                backgroundSection(design: design)
                divider
                frameSection(design: design)
            }
            Spacer()
        }
        .frame(width: 300, alignment: .leading)
    }

    /// gadgetcut_plan thumbnail copy candidates are reference-only; applying one rewrites
    /// the selected design's headline and leaves positions, labels and frames.
    private func gadgetcutCopySection(design: ThumbnailDesign, copies: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SectionLabel(text: model.t("thumbnail.studio.gadgetcut_plan.title"))
                Badge(text: model.t("finish.gadgetcut_plan.badge"), color: Theme.accent)
            }
            Hint(text: model.t("thumbnail.studio.gadgetcut_plan.hint"), size: 8.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(copies.enumerated()), id: \.offset) { index, copy in
                        HStack(alignment: .top, spacing: 6) {
                            Text(copy)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.text2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if design.headline == copy {
                                Badge(text: model.t("finish.gadgetcut_plan.active"), color: Theme.success)
                                    .scaleEffect(0.8)
                            } else {
                                studioButton(model.t("thumbnail.studio.applyCopy")) {
                                    applyGadgetcutCopy(at: index)
                                }
                            }
                        }
                        .padding(5)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))
                    }
                }
            }
            .frame(maxHeight: 150)
        }
    }

    private func applyGadgetcutCopy(at index: Int) {
        commit()
        model.applyGadgetcutThumbnailCopy(at: index, to: selected)
        designs = model.ensureThumbnailDesigns()
        selected = min(selected, max(designs.count - 1, 0))
        refreshPreview()
    }

    private var divider: some View {
        Divider().overlay(Theme.stroke)
    }

    private var copySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: model.t("thumbnail.studio.copy"))
            textField(model.t("thumbnail.studio.headline"), keyPath: \.headline, limit: 80)
            textField(model.t("thumbnail.studio.price"), keyPath: \.priceText, limit: 30)
            textField(model.t("thumbnail.studio.label"), keyPath: \.labelText, limit: 24)
            Hint(text: model.t("thumbnail.studio.copyHint"), size: 8.5)
        }
    }

    private func backgroundSection(design: ThumbnailDesign) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("thumbnail.studio.background"))
            HStack(spacing: 6) {
                studioButton(model.t("thumbnail.studio.useProductImage"), action: useProductImage)
                studioButton(model.t("thumbnail.studio.chooseImage"), action: pickImage)
            }
            Text(backgroundName(for: design))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
        }
    }

    private func frameSection(design: ThumbnailDesign) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("thumbnail.studio.frame"))
            HStack(spacing: 6) {
                studioButton(model.t("thumbnail.studio.chooseFrame"), action: pickFrame)
                if design.framePath != nil {
                    studioButton(model.t("thumbnail.studio.removeFrame"), tint: Theme.danger) {
                        guard designs.indices.contains(selected) else { return }
                        designs[selected].framePath = nil
                        commit()
                    }
                }
            }
            if design.framePath != nil {
                frameScaleRow
            } else {
                Hint(text: model.t("thumbnail.studio.frameHint"), size: 8.5)
            }
        }
    }

    private var frameScaleRow: some View {
        HStack(spacing: 8) {
            Text(model.t("thumbnail.studio.frameScale"))
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
            Slider(value: frameScaleBinding, in: 0.5...1.4)
                .frame(width: 120)
            Text(String(format: "%.2f×", frameScaleBinding.wrappedValue))
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(Theme.text3)
        }
    }

    private var frameScaleBinding: Binding<Double> {
        Binding(
            get: { designs[safe: selected]?.clampedFrameScale ?? 1 },
            set: { value in
                guard designs.indices.contains(selected) else { return }
                designs[selected].frameScale = min(max(value, 0.5), 1.4)
            }
        )
    }

    private func studioButton(_ title: String, tint: Color = Theme.text2, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
    }

    private func textField(_ title: String, keyPath: WritableKeyPath<ThumbnailDesign, String>, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(Theme.text3)
            TextField(title, text: Binding(
                get: { designs[safe: selected]?[keyPath: keyPath] ?? "" },
                set: { value in
                    guard designs.indices.contains(selected) else { return }
                    designs[selected][keyPath: keyPath] = String(value.prefix(limit))
                }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(Theme.text)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
        }
    }

    // MARK: Data

    private var selectedDesign: ThumbnailDesign? {
        designs[safe: selected]
    }

    private func loadDesigns() {
        designs = model.ensureThumbnailDesigns()
        selected = min(selected, max(designs.count - 1, 0))
        refreshPreview()
    }

    private func refreshPreview() {
        guard let design = selectedDesign else {
            preview = nil
            return
        }
        preview = ThumbnailComposer.image(
            for: design,
            size: CGSize(width: canvasWidth * 2, height: canvasHeight * 2)
        )
    }

    private func commit() {
        guard !designs.isEmpty else { return }
        model.updateThumbnailDesigns(designs)
    }

    private func backgroundName(for design: ThumbnailDesign) -> String {
        guard let path = design.backgroundPath, !path.isEmpty else {
            return model.t("thumbnail.studio.backgroundGradient")
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    private func useProductImage() {
        guard designs.indices.contains(selected) else { return }
        designs[selected].backgroundPath = model.project?.product?.primaryImage?.localPath
        commit()
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.title = model.t("thumbnail.studio.chooseImage")
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard designs.indices.contains(selected) else { return }
        designs[selected].backgroundPath = url.path
        commit()
    }

    private func pickFrame() {
        let panel = NSOpenPanel()
        panel.title = model.t("thumbnail.studio.chooseFrame")
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard designs.indices.contains(selected) else { return }
        designs[selected].framePath = url.path
        commit()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
