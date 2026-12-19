import SwiftUI

/// Which of the signed-in layouts a window gets, by its width.
///
/// - `compact` (under 600 pt): the iPhone's tabs (`MainTabView`),
///   unchanged; also the iPhone Duo's cover screen and a narrow iPad window.
/// - `duo` (600 to 900 pt): the list and the thread side by side, the iPhone Duo's open
///   screens and a mid-width iPad window.
/// - `regular` (900 pt and wider): the sidebar, the list and the thread
///   (`RegularSplitView`), the iPad's full screen in either orientation and the iPhone
///   Duo's open screens in landscape; the sidebar floats where docking it would leave the
///   thread too narrow (`RegularColumnWidths`).
nonisolated enum AppLayout: Equatable, Sendable {
    case compact
    case duo
    case regular

    /// Where the two-column layout starts.
    static let duoWidth: CGFloat = 600
    /// Where the sidebar, list and thread layout starts.
    static let regularWidth: CGFloat = 900

    /// By width alone: an open foldable or half an iPad may report a compact size class
    /// while having room for two columns.
    init(width: CGFloat) {
        if width < Self.duoWidth {
            self = .compact
        } else if width < Self.regularWidth {
            self = .duo
        } else {
            self = .regular
        }
    }
}
