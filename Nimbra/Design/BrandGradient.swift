import SwiftUI

// The primary fill, in Nimbra's colours as the kit draws them, or in the theme's two ends
// (`ThemeColors`), as the Mac's `primary()`.

nonisolated extension UIColor {
    /// The desktop's primary fill: violet #9788FF into rose #FF88BD.
    static let brandStart = brand(nimbra: 0x9788FF) { $0.brand.from }
    static let brandEnd = brand(nimbra: 0xFF88BD) { $0.brand.to }
    /// The kit's primary Button: violet #8B7CFF, orchid #C06BE0, rose #FF7AB6.
    static let brandViolet = brand(nimbra: 0x8B7CFF) { $0.brand.from }
    static let brandOrchid = brand(nimbra: 0xC06BE0) { mix($0.brand.from, $0.brand.to) }
    static let brandRose = brand(nimbra: 0xFF7AB6) { $0.brand.to }
}

extension ShapeStyle where Self == LinearGradient {
    /// The desktop's primary fill (Send, Compose): violet into rose.
    static var brand: LinearGradient {
        LinearGradient(
            colors: [Color(uiColor: .brandStart), Color(uiColor: .brandEnd)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    /// The kit's primary Button (iOS/Button, Kind=Primary): violet, orchid at 55%, rose.
    static var brandButton: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color(uiColor: .brandViolet), location: 0),
                .init(color: Color(uiColor: .brandOrchid), location: 0.55),
                .init(color: Color(uiColor: .brandRose), location: 1),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

extension ShapeStyle where Self == AngularGradient {
    /// The brand's violet, orchid and rose around a circle, back to violet so the ring has
    /// no seam (pull to refresh's ring).
    static var brandRing: AngularGradient {
        AngularGradient(
            colors: [
                Color(uiColor: .brandViolet),
                Color(uiColor: .brandOrchid),
                Color(uiColor: .brandRose),
                Color(uiColor: .brandViolet),
            ],
            center: .center
        )
    }
}
