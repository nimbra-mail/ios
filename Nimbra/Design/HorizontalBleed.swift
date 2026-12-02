import SwiftUI

/// A rectangle wider than its frame by `horizontal` on each side: clips what spills above or
/// below, not what bleeds to the screen's edges on purpose (the mail view's page).
nonisolated struct HorizontalBleed: Shape {
    let horizontal: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -horizontal, dy: 0))
    }
}
