import SwiftUI

/// One of an account's own labels (IMAP: a folder), in the engine's order.
nonisolated struct MailLabel: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Its place in the list, which picks its tint when it has no colour.
    let index: Int
    /// Its colour (`#rrggbb`), picked here or kept by the server (Gmail's); nil for none.
    var color: String?

    /// The tint of its tag: its colour, else by place, as the Mac tints its labels
    /// (violet, amber, rose, sky, mint, then again; Mono's are all secondary text).
    @MainActor var tint: Color { Color(engineHex: color) ?? Self.tint(at: index) }

    /// The tint of the label at `index` in the list.
    @MainActor static func tint(at index: Int) -> Color {
        Color(uiColor: UIColor.labelTints[index % UIColor.labelTints.count])
    }
}
