import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0B0B10)
    static let surface = Color(hex: 0x14141B)
    static let elevated = Color(hex: 0x1C1C26)
    static let canvas = Color(hex: 0x050507)
    static let stroke = Color.white.opacity(0.08)
    static let strokeStrong = Color.white.opacity(0.14)
    static let text = Color(hex: 0xF5F5F7)
    static let text2 = Color(hex: 0xA1A1AA)
    static let text3 = Color(hex: 0x6B6B76)
    static let accent = Color(hex: 0x6D5EF8)
    static let accentSoft = Color(hex: 0x6D5EF8, alpha: 0.16)
    static let cyan = Color(hex: 0x22D3EE)
    static let success = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xFFD60A)
    static let danger = Color(hex: 0xFF453A)

    static let radiusS: CGFloat = 8
    static let radiusM: CGFloat = 12
    static let radiusL: CGFloat = 16
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    init?(hexString: String) {
        var value = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(hex: number)
    }
}

extension View {
    func panelBackground() -> some View {
        background(Theme.surface)
    }

    func cardStyle() -> some View {
        padding(12)
            .background(Theme.elevated)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }
}
