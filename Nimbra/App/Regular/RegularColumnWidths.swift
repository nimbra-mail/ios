import CoreGraphics

/// How the regular layout (`RegularSplitView`) shares the width inside the safe area between
/// the sidebar, the list and the thread.
///
/// The sidebar docks beside the list only in landscape, and only where the thread keeps at
/// least about the iPad mini's landscape width beside it; elsewhere it floats over the columns, as
/// in portrait. So the iPhone Duo's open screens in landscape (951 pt) read beside the list
/// alone, and Show sidebar floats it.
nonisolated struct RegularColumnWidths: Equatable, Sendable {
    /// The sidebar's width (Figma: 320).
    static let sidebarWidth: CGFloat = 320
    /// The docked sidebar's glass, in from the screen's edge (Figma: 8).
    static let sidebarInset: CGFloat = 8
    /// The list column's width (Figma: 384).
    static let listWidth: CGFloat = 384
    /// The narrowest the list gets beside the thread.
    static let minimumListWidth: CGFloat = 300
    /// The list's share of a width too narrow for its own, so the thread keeps the larger part.
    static let listShare: CGFloat = 0.42
    /// The line between the list and the thread.
    static let separatorWidth: CGFloat = 1
    /// The narrowest thread the docked sidebar may leave: a little under the iPad mini's in
    /// landscape (420 pt of its 1133, beside the sidebar, its inset, the list and the line),
    /// so every iPad keeps it there while the iPhone Duo's 951 pt does not.
    static let minimumReaderWidth: CGFloat = 400

    /// The width inside the safe area.
    let available: CGFloat
    let isLandscape: Bool

    /// Whether the sidebar can sit beside the list; otherwise it floats over the columns.
    var canDockSidebar: Bool {
        isLandscape
            && available >= Self.sidebarWidth + Self.sidebarInset + Self.listWidth + Self.separatorWidth + Self.minimumReaderWidth
    }

    /// The list column's width: its own, unless that would leave the thread the smaller part.
    var list: CGFloat {
        min(available, Self.listWidth, max(Self.minimumListWidth, (available * Self.listShare).rounded()))
    }
}
