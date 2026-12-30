import SwiftUI

/// The strip's heights, from its text's line and its icons, which follow Dynamic Type.
nonisolated struct CategoryStripMetrics: Equatable {
    /// A line of the names at full size (`subheadMedium`).
    let line: CGFloat
    /// The icons as drawn.
    let icon: CGFloat

    /// The icons' size before Dynamic Type.
    static let iconSize: CGFloat = 20
    /// Over the strip, and under it once folded.
    static let above: CGFloat = 6
    static let below: CGFloat = 6
    /// What a box takes a touch on over and under what is drawn of it, out of the space above
    /// and below: folded, it is a full 44 pt for the finger.
    static let touchMargin: CGFloat = 2
    /// Between the icon and the name under it.
    static let gap: CGFloat = 2
    private static let inset: CGFloat = 7

    var open: CGFloat { Self.inset + icon + Self.gap + line * textScale(folded: false) + Self.inset }
    var folded: CGFloat { max(icon, line) + 20 }

    func height(folded isFolded: Bool) -> CGFloat { isFolded ? folded : open }

    /// The height that takes touches, and that the strip scrolls in.
    func touchHeight(folded: Bool) -> CGFloat { height(folded: folded) + 2 * Self.touchMargin }

    /// Under an icon the names are smaller than beside it.
    func textScale(folded: Bool) -> CGFloat { folded ? 1 : 0.8 }

    /// Where the icon's middle is, open.
    var iconMiddle: CGFloat { Self.inset + icon / 2 }
    /// Where the name's middle is, open.
    var nameMiddle: CGFloat { open - Self.inset - line * textScale(folded: false) / 2 }

    /// What the list leaves at its top for the open strip, which hangs over it: the bar keeps
    /// its folded height, so folding never moves the list.
    var room: CGFloat { max(0, open - folded) + 6 }
}
