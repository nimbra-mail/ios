import SwiftUI

/// One of an account's own labels (IMAP: a folder), in the engine's order.
nonisolated struct MailLabel: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Its place in the list, which picks its tint.
    let index: Int

    /// The tint of its tag, by place, as the Mac tints its labels (violet, amber, rose,
    /// sky, mint, then again).
    @MainActor var tint: Color { Self.tint(at: index) }

    /// The tint of the label at `index` in the list.
    @MainActor static func tint(at index: Int) -> Color {
        switch index % 5 {
        case 0: .accentColor
        case 1: .accentAmber
        case 2: .accentRose
        case 3: .accentSky
        default: .accentMint
        }
    }
}
