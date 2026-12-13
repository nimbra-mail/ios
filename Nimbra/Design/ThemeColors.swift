import SwiftUI
import UIKit

/// The colours picked in Settings › Appearance › Colors, as on the Mac (core's
/// `theme_colors`): Nimbra, Mono, One, Nord, JetBrains or Meridian, each with a light and a
/// dark side, which Theme (`Appearance`) picks between. Kept on this device.
nonisolated enum ThemeColors: String, CaseIterable, Identifiable, Sendable {
    case nimbra, mono, one, nord, jetbrains, meridian

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "ThemeColors"

    /// The colours picked in Settings, for code outside a view.
    static var saved: ThemeColors {
        UserDefaults.standard.string(forKey: key).flatMap(ThemeColors.init(rawValue:)) ?? .nimbra
    }

    /// Its name, the same in every language (the Mac's `ThemeColors::name`).
    var name: String {
        switch self {
        case .nimbra: "Nimbra"
        case .mono: "Mono"
        case .one: "One"
        case .nord: "Nord"
        case .jetbrains: "JetBrains"
        case .meridian: "Meridian"
        }
    }

    /// Its values for one side, from the Mac's palettes (`desktop/src/theme.rs`). Nimbra's
    /// are the asset catalog's, the `Nimbra` collection in Figma.
    func values(dark: Bool) -> ThemeValues {
        switch (self, dark) {
        case (.nimbra, false): ThemeValues(list: 0xFFFFFF, raised: 0xFFFFFF, text: (0x17161C, 0x55535E, 0x8C8A95, 0xBCBAC3), accents: (0x6E5CF6, 0xE4528F, 0xE58A2E, 0x1FAF7C, 0x2B93E0), app: 0xE7E3DD, brand: (0x9788FF, 0xFF88BD))
        case (.nimbra, true): ThemeValues(list: 0x0E0E14, raised: 0x17171F, text: (0xF5F3EF, 0xB4B2BC, 0x77757F, 0x4A4955), accents: (0x8B7CFF, 0xFF7AB6, 0xFFB86B, 0x5EE6B0, 0x6CC4FF), app: 0x050508, brand: (0x9788FF, 0xFF88BD))
        case (.mono, false): ThemeValues(list: 0xFFFFFF, raised: 0xFFFFFF, text: (0x0A0A0A, 0x404040, 0x737373, 0xA3A3A3), accents: (0x171717, 0xDC2626, 0x737373, 0x525252, 0x8A8A8A), app: 0xF5F5F5, brand: (0x404040, 0x262626))
        case (.mono, true): ThemeValues(list: 0x000000, raised: 0x111111, text: (0xEDEDED, 0xB4B4B4, 0x8F8F8F, 0x5A5A5A), accents: (0x808080, 0xE5484D, 0xA1A1A1, 0x8F8F8F, 0xB4B4B4), app: 0x000000, brand: (0x404040, 0x262626))
        case (.one, false): ThemeValues(list: 0xFAFAFA, raised: 0xFFFFFF, text: (0x232324, 0x383A42, 0x696C77, 0xA0A1A7), accents: (0x4078F2, 0xE45649, 0xC18401, 0x50A14F, 0x0184BC), app: 0xE5E5E6, brand: (0x61AFEF, 0xC678DD))
        case (.one, true): ThemeValues(list: 0x282C34, raised: 0x2C313A, text: (0xD7DAE0, 0xABB2BF, 0x7F848E, 0x5C6370), accents: (0x61AFEF, 0xE06C75, 0xD19A66, 0x98C379, 0x56B6C2), app: 0x181A1F, brand: (0x61AFEF, 0xC678DD))
        case (.nord, false): ThemeValues(list: 0xECEFF4, raised: 0xF8F9FB, text: (0x2E3440, 0x3B4252, 0x4C566A, 0x8A93A6), accents: (0x5E81AC, 0xBF616A, 0xD08770, 0x7B9A62, 0x4C8BA3), app: 0xD8DEE9, brand: (0x5E81AC, 0x81A1C1))
        case (.nord, true): ThemeValues(list: 0x2E3440, raised: 0x3B4252, text: (0xECEFF4, 0xD8DEE9, 0x9AA5BA, 0x667084), accents: (0x88C0D0, 0xBF616A, 0xD08770, 0xA3BE8C, 0x81A1C1), app: 0x242933, brand: (0x5E81AC, 0x81A1C1))
        case (.jetbrains, false): ThemeValues(list: 0xFFFFFF, raised: 0xFFFFFF, text: (0x000000, 0x494B57, 0x6C707E, 0xA8ADBD), accents: (0x3574F0, 0xE55233, 0xC27D04, 0x208A3C, 0x1A9EAD), app: 0xEBECF0, brand: (0x3574F0, 0x3574F0))
        case (.jetbrains, true): ThemeValues(list: 0x1E1F22, raised: 0x2B2D30, text: (0xDFE1E5, 0xCED0D6, 0x868A91, 0x6F737A), accents: (0x548AF7, 0xDB5C5C, 0xD6AE58, 0x5FAD65, 0x2FC3D2), app: 0x111214, brand: (0x3574F0, 0x3574F0))
        case (.meridian, false): ThemeValues(list: 0xF8F9FB, raised: 0xFFFFFF, text: (0x1B2330, 0x3C4656, 0x6A7383, 0xA2A9B4), accents: (0x3B608F, 0xB8694A, 0xB7862F, 0x3F8A64, 0x3F7FB5), app: 0xE2E5EA, brand: (0x3B608F, 0x6B8DB8))
        case (.meridian, true): ThemeValues(list: 0x111418, raised: 0x1C2027, text: (0xE8EBEF, 0xC0C6CF, 0x8A929E, 0x5C6470), accents: (0x6B8DB8, 0xD18866, 0xD9A55B, 0x6FAE8E, 0x6FA8D6), app: 0x0B0D10, brand: (0x3B608F, 0x6B8DB8))
        }
    }
}

/// One side of a theme's colours, as `0xRRGGBB`.
nonisolated struct ThemeValues: Sendable {
    /// `bg/list`, `surface/raised`.
    var list, raised: UInt32
    /// `text/primary`, `text/secondary`, `text/tertiary`, `text/faint`.
    var text: (primary: UInt32, secondary: UInt32, tertiary: UInt32, faint: UInt32)
    /// `accent/violet` (the accent), `accent/rose`, `accent/amber`, `accent/mint`, `accent/sky`.
    var accents: (violet: UInt32, rose: UInt32, amber: UInt32, mint: UInt32, sky: UInt32)
    /// `bg/app`.
    var app: UInt32
    /// The primary fill's two ends (Send, Compose, the primary button).
    var brand: (from: UInt32, to: UInt32)
}

// MARK: - The trait

/// The theme's colours as a trait of every window (`appliesAppearance`), so the app's
/// colours (`UIColor.themed`) resolve to them and change at once when it changes, as they
/// do for light and dark.
nonisolated struct ThemeColorsTrait: UITraitDefinition {
    static let defaultValue = ThemeColors.nimbra
    static let affectsColorAppearance = true
    static let name = "ThemeColors"
}

nonisolated extension UITraitCollection {
    var themeColors: ThemeColors { self[ThemeColorsTrait.self] }
}

nonisolated extension UIMutableTraits {
    var themeColors: ThemeColors {
        get { self[ThemeColorsTrait.self] }
        set { self[ThemeColorsTrait.self] = newValue }
    }
}

/// The trait in SwiftUI's environment too, both ways, so a colour SwiftUI resolves sees it.
nonisolated struct ThemeColorsKey: EnvironmentKey, UITraitBridgedEnvironmentKey {
    static let defaultValue = ThemeColors.nimbra

    static func read(from traitCollection: UITraitCollection) -> ThemeColors {
        traitCollection.themeColors
    }

    static func write(to mutableTraits: inout UIMutableTraits, value: ThemeColors) {
        mutableTraits.themeColors = value
    }
}

extension EnvironmentValues {
    var themeColors: ThemeColors {
        get { self[ThemeColorsKey.self] }
        set { self[ThemeColorsKey.self] = newValue }
    }
}

// MARK: - The colours

nonisolated extension UIColor {
    /// A colour that follows the theme: Nimbra's from the asset catalog (`resource`), the
    /// others' from their values (`pick`), on the side light or dark picks.
    static func themed(_ resource: String, _ pick: @escaping @Sendable (ThemeValues) -> UInt32) -> UIColor {
        themed(resource) { values, _ in UIColor(rgb: pick(values)) }
    }

    /// A colour that follows the theme, made from its values and whether it is dark.
    static func themed(_ resource: String, _ make: @escaping @Sendable (ThemeValues, Bool) -> UIColor) -> UIColor {
        let catalog = UIColor(resource: ColorResource(name: resource, bundle: .main))
        return UIColor { traits in
            let theme = traits.themeColors
            guard theme != .nimbra else { return catalog.resolvedColor(with: traits) }
            let dark = traits.userInterfaceStyle == .dark
            return make(theme.values(dark: dark), dark)
        }
    }

    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }

    // Following the theme.
    static let bgApp = themed("BgApp") { $0.app }
    static let bgList = themed("BgList") { $0.list }
    static let surfaceRaised = themed("SurfaceRaised") { $0.raised }
    static let textPrimary = themed("TextPrimary") { $0.text.primary }
    static let textSecondary = themed("TextSecondary") { $0.text.secondary }
    static let textTertiary = themed("TextTertiary") { $0.text.tertiary }
    static let textFaint = themed("TextFaint") { $0.text.faint }
    static let accent = themed("AccentColor") { $0.accents.violet }
    static let accentRose = themed("AccentRose") { $0.accents.rose }
    static let accentAmber = themed("AccentAmber") { $0.accents.amber }
    static let accentMint = themed("AccentMint") { $0.accents.mint }
    static let accentSky = themed("AccentSky") { $0.accents.sky }
    /// The accent at 9% (light) or 13% (dark), as the Mac selects.
    static let surfaceSelected = themed("SurfaceSelected") { values, dark in
        UIColor(rgb: values.accents.violet, alpha: dark ? 0.13 : 0.09)
    }

    // The same in every theme: ink at an opacity, or white.
    static let borderSubtle = UIColor(resource: ColorResource(name: "BorderSubtle", bundle: .main))
    static let borderStrong = UIColor(resource: ColorResource(name: "BorderStrong", bundle: .main))
    static let surfaceHover = UIColor(resource: ColorResource(name: "SurfaceHover", bundle: .main))
    static let surfaceGlass = UIColor(resource: ColorResource(name: "SurfaceGlass", bundle: .main))
    static let horizon = UIColor(resource: ColorResource(name: "Horizon", bundle: .main))
    static let onAccent = UIColor(resource: ColorResource(name: "OnAccent", bundle: .main))
    static let scrim = UIColor(resource: ColorResource(name: "Scrim", bundle: .main))
    /// A floating card's shadow, as the Mac's popups cast it (the first-sync card).
    static let shadow = UIColor(resource: ColorResource(name: "Shadow", bundle: .main))

    /// A label's tag tint, by place (violet, amber, rose, sky, mint). Mono tints every
    /// label with secondary text, as the Mac does.
    static let labelTints: [UIColor] = [accent, accentAmber, accentRose, accentSky, accentMint].map { tint in
        UIColor { traits in
            (traits.themeColors == .mono ? textSecondary : tint).resolvedColor(with: traits)
        }
    }

    /// A progress bar's fill (Undo send's countdown): the accent, or in Mono, whose accent
    /// is grey in dark mode, the text colour, so the bar shows as on the Mac (`bar_fill`).
    static let progress = UIColor { traits in
        (traits.themeColors == .mono ? textPrimary : accent).resolvedColor(with: traits)
    }

    /// A stop of the primary fill (`BrandGradient`): Nimbra's own colour (`nimbra`), else
    /// the theme's (`themed`), its two ends or a step between them.
    static func brand(nimbra: UInt32, _ themed: @escaping @Sendable (ThemeValues) -> UInt32) -> UIColor {
        UIColor { traits in
            let theme = traits.themeColors
            guard theme != .nimbra else { return UIColor(rgb: nimbra) }
            return UIColor(rgb: themed(theme.values(dark: traits.userInterfaceStyle == .dark)))
        }
    }

    /// Halfway between two colours, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32) -> UInt32 {
        let channel = { (shift: UInt32) in (((a >> shift) & 0xFF) + ((b >> shift) & 0xFF)) / 2 }
        return channel(16) << 16 | channel(8) << 8 | channel(0)
    }
}

nonisolated extension Color {
    static var bgApp: Color { Color(uiColor: .bgApp) }
    static var bgList: Color { Color(uiColor: .bgList) }
    static var surfaceRaised: Color { Color(uiColor: .surfaceRaised) }
    static var surfaceSelected: Color { Color(uiColor: .surfaceSelected) }
    static var surfaceHover: Color { Color(uiColor: .surfaceHover) }
    static var surfaceGlass: Color { Color(uiColor: .surfaceGlass) }
    static var textPrimary: Color { Color(uiColor: .textPrimary) }
    static var textSecondary: Color { Color(uiColor: .textSecondary) }
    static var textTertiary: Color { Color(uiColor: .textTertiary) }
    static var textFaint: Color { Color(uiColor: .textFaint) }
    /// `accent/violet`, the app's accent: use it rather than `Color.accentColor`, which is
    /// the asset catalog's alone.
    static var accent: Color { Color(uiColor: .accent) }
    static var accentRose: Color { Color(uiColor: .accentRose) }
    static var accentAmber: Color { Color(uiColor: .accentAmber) }
    static var accentMint: Color { Color(uiColor: .accentMint) }
    static var accentSky: Color { Color(uiColor: .accentSky) }
    static var borderSubtle: Color { Color(uiColor: .borderSubtle) }
    static var borderStrong: Color { Color(uiColor: .borderStrong) }
    static var horizon: Color { Color(uiColor: .horizon) }
    static var onAccent: Color { Color(uiColor: .onAccent) }
    static var scrim: Color { Color(uiColor: .scrim) }
    static var shadow: Color { Color(uiColor: .shadow) }
    static var progress: Color { Color(uiColor: .progress) }
}

nonisolated extension ShapeStyle where Self == Color {
    static var bgApp: Color { .bgApp }
    static var bgList: Color { .bgList }
    static var surfaceRaised: Color { .surfaceRaised }
    static var surfaceSelected: Color { .surfaceSelected }
    static var surfaceHover: Color { .surfaceHover }
    static var surfaceGlass: Color { .surfaceGlass }
    static var textPrimary: Color { .textPrimary }
    static var textSecondary: Color { .textSecondary }
    static var textTertiary: Color { .textTertiary }
    static var textFaint: Color { .textFaint }
    static var accent: Color { .accent }
    static var accentRose: Color { .accentRose }
    static var accentAmber: Color { .accentAmber }
    static var accentMint: Color { .accentMint }
    static var accentSky: Color { .accentSky }
    static var borderSubtle: Color { .borderSubtle }
    static var borderStrong: Color { .borderStrong }
    static var horizon: Color { .horizon }
    static var onAccent: Color { .onAccent }
    static var scrim: Color { .scrim }
}
