import SwiftUI
import WidgetKit

/// The app's own colours (`Assets.xcassets/Colors`), light and dark.
nonisolated enum Ink {
    static let surface = pair(0xFFFFFF, 0x0E0E14)
    static let first = Shade(color: pair(0x17161C, 0xF5F3EF), strength: 1)
    static let second = Shade(color: pair(0x55535E, 0xB4B2BC), strength: 0.7)
    static let third = Shade(color: pair(0x6F6D7A, 0x898895), strength: 0.7)
    static let accent = pair(0x6E5CF6, 0x8B7CFF)
    /// Behind a button's symbol.
    static let button = Shade(color: pair(0x17161C, 0xF5F3EF).opacity(0.08), strength: 0.18)
    /// On `WidgetSky`, light and dark alike.
    static let onSky = Shade(color: .white, strength: 1)
    static let onSkySecond = Shade(color: .white.opacity(0.74), strength: 0.7)

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

/// A colour of text. In the tinted and clear styles, iOS paints a widget in one colour and
/// keeps only how opaque each part is: there, what matters less is fainter.
nonisolated struct Shade: ShapeStyle {
    let color: Color
    let strength: Double

    func resolve(in environment: EnvironmentValues) -> Color {
        environment.widgetRenderingMode == .fullColor ? color : .white.opacity(strength)
    }
}

nonisolated extension Color {
    /// `#rrggbb`, or nothing.
    init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7, let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(uiColor: UIColor(rgb: rgb))
    }
}

private nonisolated extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}

nonisolated extension Font {
    /// Geist, as in the app, following the text size set on the iPhone.
    static func nimbra(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Geist-SemiBold" : "Geist-Regular", size: size, relativeTo: .footnote)
    }
}
