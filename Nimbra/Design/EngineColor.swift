import SwiftUI

// The colours an account or a label is given: the engine's palette (`colorPalette()`,
// Gmail's own, as on the Mac), kept as `#rrggbb`. They are not Figma variables: the user
// picks them, so they are drawn as they are, in Light and Dark alike (the colour Gmail
// shows). Turned into a `Color` here and nowhere else.

nonisolated extension Color {
    /// An engine colour (`#rrggbb`, any case). Nil for none, and for anything else.
    init?(engineHex hex: String?) {
        guard let hex, hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension Color {
    /// What is selected, tinted with an account's colour as lightly as surface/selected is
    /// with the accent (9% in Light, 13% in Dark); surface/selected without one.
    static func selected(tint: Color?, in scheme: ColorScheme) -> Color {
        guard let tint else { return .surfaceSelected }
        return tint.opacity(scheme == .dark ? 0.13 : 0.09)
    }
}

/// An account's colour for what is selected while it is shown (`Account.tint`): the
/// accent's place in the rows inside it. Nil keeps the accent.
extension EnvironmentValues {
    @Entry var accountTint: Color?
}

/// An account's colour as a small dot after its name in account rows; nothing without one.
struct AccountColorDot: View {
    let account: Account

    var body: some View {
        if let tint = account.tint {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
    }
}
