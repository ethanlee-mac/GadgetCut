import SwiftUI

struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var hoveringStep: AppModel.Step?

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                AppLogo(size: 22)
                Text("GadgetCut")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("v\(Bundle.main.shortVersion)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            .frame(width: Metrics.leftPanel, alignment: .leading)
            .padding(.leading, 14)

            HStack(spacing: 6) {
                ForEach(AppModel.Step.allCases) { step in
                    stepButton(step)
                    if step != .finish {
                        Rectangle().fill(Theme.stroke).frame(width: 18, height: 1)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8) {
                SegmentedControl(
                    items: Aspect.allCases,
                    title: { $0.label },
                    selection: Binding(get: { model.aspect }, set: { model.aspect = $0 }),
                    compact: true
                )
                .frame(width: 104)
                .help(model.t("aspect.toolbar.help"))

                Rectangle().fill(Theme.stroke).frame(width: 1, height: 18)

                if let productURL = model.focusedProductLinkURL {
                    AppButton(
                        title: model.t("toolbar.viewProduct"),
                        systemName: "arrow.up.right.square",
                        compact: true,
                        action: { NSWorkspace.shared.open(productURL) }
                    )
                    .help(model.t("toolbar.viewProduct.help"))
                }

                AppButton(
                    title: model.t("toolbar.export"),
                    systemName: "square.and.arrow.down",
                    kind: .primary,
                    compact: true,
                    keyboard: "⌘E",
                    disabled: !model.canExport,
                    action: { model.startExport() }
                )

                IconButton(systemName: "gearshape", help: model.t("toolbar.settings")) {
                    openSettings()
                }
                IconButton(systemName: "ladybug", help: model.t("toolbar.debug")) {
                    openWindow(id: "debug")
                }
            }
            .padding(.trailing, 12)
        }
        .frame(height: Metrics.topBarHeight)
        .background(Theme.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.stroke).frame(height: 1)
        }
    }

    @ViewBuilder
    private func stepButton(_ step: AppModel.Step) -> some View {
        let isActive = model.step == step
        let isDone = model.step.rawValue > step.rawValue
        let enabled = step.rawValue < model.step.rawValue || (step == .compose && model.canContinue) || (step == .finish && model.project != nil)

        Button {
            guard enabled else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                model.step = step
                if step == .compose, model.selectedSceneID == nil {
                    model.selectedSceneID = model.project?.scenes.first?.id
                }
            }
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(isActive ? Theme.accent : (isDone ? Theme.accent.opacity(0.22) : Color.white.opacity(0.07)))
                        .frame(width: 18, height: 18)
                    if isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Theme.accent)
                    } else {
                        Text("\(step.rawValue + 1)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isActive ? .white : Theme.text3)
                    }
                }
                Text(model.t(step.titleKey))
                    .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Theme.text : (enabled ? Theme.text2 : Theme.text3.opacity(0.6)))
            }
            .padding(.horizontal, 7)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.05) : (hoveringStep == step ? Color.white.opacity(0.03) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hoveringStep = $0 ? step : nil }
    }
}
