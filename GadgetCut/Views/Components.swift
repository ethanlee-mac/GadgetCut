import SwiftUI

// MARK: - Layout

enum Metrics {
    static let topBarHeight: CGFloat = 48
    static let leftPanel: CGFloat = 280
    static let rightPanel: CGFloat = 320
    static let footerCompose: CGFloat = 148
    static let footerFinish: CGFloat = 218
}

// MARK: - Panel

struct PanelHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.stroke).frame(height: 1)
        }
    }
}

struct Panel<Content: View>: View {
    let width: CGFloat?
    var background: Color = Theme.surface
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(background)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Theme.stroke).frame(width: 1)
            }
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.stroke).frame(width: 1)
            }
    }
}

// MARK: - Text

struct SectionLabel: View {
    let text: String
    var color: Color = Theme.text3

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(color)
    }
}

struct Hint: View {
    let text: String
    var color: Color = Theme.text3
    var size: CGFloat = 10

    var body: some View {
        Text(text)
            .font(.system(size: size))
            .foregroundStyle(color)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Badge

struct Badge: View {
    let text: String
    var color: Color = Theme.text2
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 6)
            .frame(height: 17)
            .foregroundStyle(filled ? Theme.bg : color)
            .background(
                Capsule(style: .continuous)
                    .fill(filled ? color : color.opacity(0.10))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(color.opacity(filled ? 0 : 0.22), lineWidth: 1)
            )
    }
}

// MARK: - Save status

/// Truthful save indicator. Replaces the old static "자동 저장됨" label that
/// stayed on screen even after a failed write.
struct SaveStatusBadge: View {
    let state: AppModel.SaveState
    var translate: (String) -> String = { $0 }
    var size: CGFloat = 9

    private var tint: Color {
        switch state {
        case .idle: return Theme.text3
        case .dirty: return Theme.warning
        case .saving: return Theme.text2
        case .saved: return Theme.success
        case .failed: return Theme.danger
        }
    }

    private var text: String {
        switch state {
        case .idle:
            return translate("common.saveState.idle")
        case .dirty:
            return translate("common.saveState.dirty")
        case .saving:
            return translate("common.saveState.saving")
        case .saved(let date):
            return "\(translate("common.saveState.saved")) · \(date.formatted(date: .omitted, time: .shortened))"
        case .failed:
            return translate("common.saveState.failed")
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if case .saving = state {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.55)
                    .frame(width: 8, height: 8)
            } else {
                Circle()
                    .fill(tint)
                    .frame(width: 5, height: 5)
            }
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .help(text)
        .accessibilityLabel(text)
    }
}

// MARK: - Buttons

struct IconButton: View {
    let systemName: String
    var help: String = ""
    var size: CGFloat = 13
    var disabled: Bool = false
    var action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(disabled ? Theme.text3.opacity(0.5) : (isHovering ? Theme.text : Theme.text2))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovering ? Color.white.opacity(0.06) : .clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .onHover { isHovering = $0 }
    }
}

struct AppButton: View {
    enum Kind { case primary, standard, ghost, danger }
    let title: String
    var systemName: String? = nil
    var kind: Kind = .standard
    var compact: Bool = false
    var wide: Bool = false
    var keyboard: String? = nil
    var disabled: Bool = false
    var action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemName {
                    Image(systemName: systemName).font(.system(size: compact ? 10 : 11, weight: .semibold))
                }
                Text(title).font(.system(size: compact ? 10.5 : 11.5, weight: kind == .primary ? .semibold : .medium))
                if let keyboard {
                    Text(keyboard)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(foreground.opacity(0.55))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(foreground.opacity(0.18)))
                }
            }
            .foregroundStyle(foreground)
            .frame(height: compact ? 24 : 30)
            .frame(maxWidth: wide ? .infinity : nil)
            .padding(.horizontal, compact ? 8 : 11)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1)
        .onHover { isHovering = $0 }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .danger: return Color(hex: 0xFF8A80)
        case .ghost: return Theme.text2
        case .standard: return Theme.text
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return isHovering ? Theme.accent.opacity(0.88) : Theme.accent
        case .danger: return Theme.danger.opacity(isHovering ? 0.18 : 0.10)
        case .ghost: return isHovering ? Color.white.opacity(0.05) : .clear
        case .standard: return isHovering ? Color.white.opacity(0.08) : Color.white.opacity(0.035)
        }
    }

    private var border: Color {
        switch kind {
        case .primary: return .clear
        case .danger: return Theme.danger.opacity(0.3)
        case .ghost: return .clear
        case .standard: return Theme.stroke
        }
    }
}

// MARK: - Segmented

struct SegmentedControl<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var selection: Item
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button {
                    selection = item
                } label: {
                    Text(title(item))
                        .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                        .foregroundStyle(selection == item ? Theme.text : Theme.text3)
                        .padding(.horizontal, compact ? 7 : 9)
                        .frame(height: compact ? 21 : 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(selection == item ? Color.white.opacity(0.10) : .clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.black.opacity(0.22))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }
}

// MARK: - Slider row

struct RangeRow: View {
    let label: String
    let value: Binding<Double>
    var range: ClosedRange<Double>
    var step: Double = 1
    var display: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 10)).foregroundStyle(Theme.text2)
                Spacer()
                Text(display(value.wrappedValue))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text2)
            }
            Slider(value: value, in: range, step: step)
                .controlSize(.mini)
                .tint(Theme.accent)
        }
    }
}

// MARK: - Empty

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Theme.text3)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 11).fill(Theme.elevated))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.stroke, lineWidth: 1))
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.text3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let actionTitle, let action {
                AppButton(title: actionTitle, systemName: "sparkles", kind: .primary, action: action)
                    .padding(.top, 3)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Progress

struct ThinProgress: View {
    let value: Double
    var color: Color = Theme.accent
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(color).frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: height)
    }
}

struct Spinner: View {
    @State private var rotation: Double = 0
    var size: CGFloat = 12
    var color: Color = Theme.accent

    var body: some View {
        Circle()
            .trim(from: 0.1, to: 0.78)
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(rotation))
            .onAppear {
                withAnimation(.linear(duration: 0.75).repeatForever(autoreverses: false)) {
                    rotation = 360
                }
            }
    }
}

// MARK: - Score ring

struct ScoreRing: View {
    let score: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 4)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(score >= 80 ? Theme.success : (score >= 55 ? Theme.warning : Theme.danger),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
        }
        .frame(width: 40, height: 40)
    }
}

// MARK: - Divider

struct PanelDivider: View {
    var body: some View {
        Rectangle().fill(Theme.stroke).frame(height: 1)
    }
}

// MARK: - Toggle style

struct AppToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? Theme.accent : Color.white.opacity(0.14))
                .frame(width: 28, height: 16)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .padding(2)
                }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Logo

struct AppLogo: View {
    var size: CGFloat = 22

    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
    }
}
