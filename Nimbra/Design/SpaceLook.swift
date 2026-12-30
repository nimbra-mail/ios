import Foundation
import NimbraCore
import SwiftUI
import UIKit

/// The icons a Space can have, by the names the engine keeps (shared with the Mac). None
/// is the Letter: the first letter of its name.
nonisolated enum SpaceIcon: String, CaseIterable, Identifiable, Sendable {
    case house, briefcase, user, users, heart, star, rocket, code
    case bookOpen = "book-open"
    case sparkles, layers, zap, mail, palette

    var id: Self { self }

    /// The kit's Lucide glyph.
    var glyph: NimbraIcon {
        switch self {
        case .house: .house
        case .briefcase: .briefcase
        case .user: .user
        case .users: .users
        case .heart: .heart
        case .star: .star
        case .rocket: .rocket
        case .code: .code
        case .bookOpen: .bookOpen
        case .sparkles: .sparkles
        case .layers: .layers
        case .zap: .zap
        case .mail: .mail
        case .palette: .palette
        }
    }

    /// Its name, for VoiceOver and the menu, as the Mac names it.
    var title: Text {
        switch self {
        case .house: Text("House", comment: "Spaces: the name of a Space's icon.")
        case .briefcase: Text("Briefcase", comment: "Spaces: the name of a Space's icon.")
        case .user: Text("Person", comment: "Spaces: the name of a Space's icon.")
        // "People" and "Star" are other strings already (Search's people, the action that
        // stars a thread): the icons' names have keys of their own.
        case .users: Text(LocalizedStringResource("space-icon-users", defaultValue: "People", comment: "Spaces: the name of a Space's icon (two people), not the list of people Search offers."))
        case .heart: Text("Heart", comment: "Spaces: the name of a Space's icon.")
        case .star: Text(LocalizedStringResource("space-icon-star", defaultValue: "Star", comment: "Spaces: the name of a Space's icon (a star), not the action that stars a thread."))
        case .rocket: Text("Rocket", comment: "Spaces: the name of a Space's icon.")
        case .code: Text("Code", comment: "Spaces: the name of a Space's icon.")
        case .bookOpen: Text("Book", comment: "Spaces: the name of a Space's icon.")
        case .sparkles: Text("Sparkles", comment: "Spaces: the name of a Space's icon.")
        case .layers: Text("Layers", comment: "Spaces: the name of a Space's icon.")
        case .zap: Text("Lightning", comment: "Spaces: the name of a Space's icon.")
        case .mail: Text("Mail", comment: "Spaces: the name of a Space's icon.")
        case .palette: Text("Palette", comment: "Spaces: the name of a Space's icon.")
        }
    }

    /// A Space's icon; nil (the Letter) for none and for a name this app doesn't know.
    init?(_ name: String?) {
        guard let name, let icon = SpaceIcon(rawValue: name) else { return nil }
        self = icon
    }
}

// MARK: - Colour

/// A Space's colour: the engine's palette colour it was given (a label colour, the same in
/// Light and Dark, as an account's), or the accent without one. Its chip is the colour at
/// 16% (`wash`), and its glyph the colour made readable on that wash (`ink`).
nonisolated struct SpaceTint: Sendable {
    private let base: UIColor

    init(_ hex: String?) {
        base = UIColor(engineHex: hex) ?? .accent
    }

    /// The colour itself: the dot of a Space Pill.
    var color: Color { Color(uiColor: base) }

    /// The chip's wash.
    var wash: Color { Color(uiColor: base).opacity(Self.washOpacity) }

    /// The glyph on the wash, over `bg/list`: the colour as it is when it reads there at
    /// 3:1, else darkened (Light) or lightened (Dark) until it does, as the Mac's
    /// `space_ink_of` (a yellow on its yellow wash in Light).
    var ink: Color {
        let base = base
        return Color(uiColor: UIColor { traits in
            SpaceInk.readable(
                base.resolvedColor(with: traits), on: UIColor.bgList.resolvedColor(with: traits),
                dark: traits.userInterfaceStyle == .dark
            )
        })
    }

    /// A glyph on the colour itself: white, or black where white doesn't read at 3:1.
    var onFill: Color {
        let base = base
        return Color(uiColor: UIColor { SpaceInk.onFill(base.resolvedColor(with: $0)) })
    }

    /// The chip's fill: the Figma Space Item's 16%.
    static let washOpacity = 0.16
}

/// The contrast a Space's glyph keeps on its own wash (WCAG's 3:1 for what is not text).
nonisolated enum SpaceInk {
    static let contrast = 3.0

    /// `color` as a glyph on its wash (`color` at 16% over `base`), readable.
    static func readable(_ color: UIColor, on base: UIColor, dark: Bool) -> UIColor {
        let ink = RGB(color)
        let behind = ink.over(RGB(base), alpha: SpaceTint.washOpacity)
        if ink.contrast(with: behind) >= contrast { return color }
        let (hue, saturation, start) = ink.hsl
        var lightness = start
        for _ in 0..<50 {
            lightness = dark ? min(1, lightness + 0.02) : max(0, lightness - 0.02)
            let candidate = RGB(hue: hue, saturation: saturation, lightness: lightness)
            if candidate.contrast(with: behind) >= contrast || lightness == 0 || lightness == 1 {
                return candidate.color
            }
        }
        return dark ? .white : .black
    }

    /// White on `fill`, or black where white is too close to it.
    static func onFill(_ fill: UIColor) -> UIColor {
        RGB(.white).contrast(with: RGB(fill)) >= contrast ? .white : .black
    }

    /// An sRGB colour, 0…1 a channel.
    nonisolated struct RGB {
        var red, green, blue: Double

        init(_ color: UIColor) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            red = min(max(Double(r), 0), 1)
            green = min(max(Double(g), 0), 1)
            blue = min(max(Double(b), 0), 1)
        }

        init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        init(hue: Double, saturation: Double, lightness: Double) {
            let chroma = (1 - abs(2 * lightness - 1)) * saturation
            let h = hue * 6
            let x = chroma * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
            let (r, g, b): (Double, Double, Double) = switch h {
            case ..<1: (chroma, x, 0)
            case ..<2: (x, chroma, 0)
            case ..<3: (0, chroma, x)
            case ..<4: (0, x, chroma)
            case ..<5: (x, 0, chroma)
            default: (chroma, 0, x)
            }
            let m = lightness - chroma / 2
            self.init(red: r + m, green: g + m, blue: b + m)
        }

        var color: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }

        /// This colour at `alpha` over `base`.
        func over(_ base: RGB, alpha: Double) -> RGB {
            RGB(
                red: red * alpha + base.red * (1 - alpha),
                green: green * alpha + base.green * (1 - alpha),
                blue: blue * alpha + base.blue * (1 - alpha)
            )
        }

        /// WCAG's relative luminance.
        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        func contrast(with other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        var hsl: (Double, Double, Double) {
            let high = max(red, green, blue), low = min(red, green, blue)
            let lightness = (high + low) / 2
            guard high > low else { return (0, 0, lightness) }
            let delta = high - low
            let saturation = delta / (1 - abs(2 * lightness - 1))
            var hue: Double = switch high {
            case red: (green - blue) / delta
            case green: (blue - red) / delta + 2
            default: (red - green) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
            return (hue, min(saturation, 1), lightness)
        }
    }
}

nonisolated extension UIColor {
    /// An engine colour (`#rrggbb`, any case); nil for none and anything else.
    convenience init?(engineHex hex: String?) {
        guard let hex, hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(rgb: value)
    }
}

// MARK: - Glyph

/// A Space's glyph: its icon, or the first letter of its name (`layers` while it has none).
struct SpaceGlyph: View {
    let icon: String?
    let name: String
    var size: CGFloat = 16

    var body: some View {
        if let icon = SpaceIcon(icon) {
            Icon(icon.glyph, size: size)
        } else if let letter = name.first.map({ String($0).uppercased() }) {
            Text(verbatim: letter)
                .nimbraText(letterStyle)
                .frame(minWidth: size, minHeight: size)
                .accessibilityHidden(true)
        } else {
            Icon(.layers, size: size)
        }
    }
}

extension SpaceGlyph {
    /// The Letter at about three quarters of the icon's size, as the Figma icon grid's "F".
    private var letterStyle: NimbraTextStyle {
        size >= 28 ? .subject : size >= 20 ? .subheadMedium : .caption
    }

    init(_ space: NimbraCore.Space, size: CGFloat = 16) {
        self.init(icon: space.icon, name: space.name, size: size)
    }
}

// MARK: - The kit's Space Item

/// The kit's iOS/Space Bar Item: a Space in the switcher's row, measured as in the phone's
/// bar (`SpaceRow`). Shown, its glyph in its colour on its 16% wash, with its name; otherwise
/// its glyph alone in text/secondary, with a violet dot for unread mail (grey when the Space
/// is muted).
struct SpaceItem: View {
    let icon: String?
    let name: String
    let tint: SpaceTint
    let isShown: Bool
    /// Its unread dot: none, violet, or grey (muted).
    var dot: Dot = .none
    /// The row's, in which the wash slides from one Space to the next.
    var row: Namespace.ID?

    enum Dot { case none, unread, muted }

    static let glyphSize: CGFloat = 22
    static let height = TabBarGeometry.height - 2 * TabBarGeometry.inset

    var body: some View {
        HStack(spacing: SpaceRow.nameStart - SpaceRow.nameLead - Self.glyphSize) {
            SpaceGlyph(icon: icon, name: name, size: Self.glyphSize)
                .foregroundStyle(isShown ? tint.ink : Color.textSecondary)
                .overlay(alignment: .topTrailing) {
                    if dot != .none, !isShown {
                        SpaceUnreadDot(color: dot == .muted ? .textFaint : .accent, size: 7)
                            .offset(x: 5.5, y: -6.5)
                    }
                }
            if isShown, !name.isEmpty {
                WidthCap(most: SpaceRow.longestItem - SpaceRow.nameStart - SpaceRow.nameEnd) {
                    Text(verbatim: name)
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                }
                .transition(.opacity)
            }
        }
        .padding(.leading, isShown && !name.isEmpty ? SpaceRow.nameLead : 0)
        .padding(.trailing, isShown && !name.isEmpty ? SpaceRow.nameEnd : 0)
        .frame(minWidth: SpaceRow.itemWidth)
        .frame(height: Self.height)
        .background {
            if isShown {
                if let row {
                    Capsule().fill(tint.wash).matchedGeometryEffect(id: "wash", in: row)
                } else {
                    Capsule().fill(tint.wash)
                }
            }
        }
        .contentShape(.capsule)
    }
}

/// A Space's unread dot, cut out of what is under it by a ring in the page's colour.
struct SpaceUnreadDot: View {
    let color: Color
    let size: CGFloat
    private static let ring: CGFloat = 1.5

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .padding(Self.ring)
            .background(Circle().fill(Color.bgList))
            .accessibilityHidden(true)
    }
}

/// Its content as wide as it likes, up to `most`: also in a sideways scroll, which offers
/// endless room.
private struct WidthCap: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified).width
        return content.sizeThatFits(ProposedViewSize(width: min(ideal, most, proposal.width ?? .infinity), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension SpaceItem {
    init(_ space: NimbraCore.Space, isShown: Bool, dot: Dot = .none, row: Namespace.ID? = nil) {
        self.init(icon: space.icon, name: space.name, tint: SpaceTint(space.color), isShown: isShown, dot: dot, row: row)
    }
}

/// A Space's glyph on its wash in a rounded square: the cards in Settings › Spaces, the
/// account page's Space, the icon grid (`side` square, `glyph` the icon's size).
struct SpaceChip: View {
    let icon: String?
    let name: String
    let tint: SpaceTint
    var side: CGFloat = 32
    var glyph: CGFloat = 16
    var radius: CGFloat = 9

    var body: some View {
        SpaceGlyph(icon: icon, name: name, size: glyph)
            .foregroundStyle(tint.ink)
            .frame(width: side, height: side)
            .background(tint.wash, in: .rect(cornerRadius: radius))
    }
}

extension SpaceChip {
    init(_ space: NimbraCore.Space, side: CGFloat = 32, glyph: CGFloat = 16, radius: CGFloat = 9) {
        self.init(icon: space.icon, name: space.name, tint: SpaceTint(space.color), side: side, glyph: glyph, radius: radius)
    }
}

// MARK: - The kit's Space Pill

/// The kit's iOS/Space Pill: which Space an account is in, its name after a dot in its
/// colour, on its 16% wash (an empty Space's Move here rows).
struct SpacePill: View {
    let space: NimbraCore.Space

    var body: some View {
        let tint = SpaceTint(space.color)
        HStack(spacing: 5) {
            Circle().fill(tint.color).frame(width: 6, height: 6)
            Text(verbatim: space.name)
                .nimbraText(.caption)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
        }
        .padding(.leading, 8)
        .padding(.trailing, 9)
        .padding(.vertical, 3)
        .background(tint.wash, in: .capsule)
    }
}
