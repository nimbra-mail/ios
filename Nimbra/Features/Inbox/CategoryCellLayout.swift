import SwiftUI

/// One box of the strip: its icon, name and unread count, in this order. Open, the icon is
/// centered over "People 3"; folded, they are on one line, without the name unless the box
/// is the one shown.
struct CategoryCellLayout: Layout {
    let isFolded: Bool
    let isSelected: Bool
    let metrics: CategoryStripMetrics

    /// A count of 0: it takes no room.
    struct IsAbsent: LayoutValueKey {
        nonisolated static let defaultValue = false
    }

    private static let afterIcon: CGFloat = 7
    private static let beforeCount: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? parts(subviews).width, height: proposal.height ?? metrics.height(folded: isFolded))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let parts = parts(subviews)
        let left = bounds.midX - parts.width / 2
        let icon = CGPoint(
            x: isFolded ? left + metrics.icon / 2 : bounds.midX,
            y: isFolded ? bounds.midY : bounds.minY + metrics.iconMiddle
        )
        let line = isFolded ? bounds.midY : bounds.minY + metrics.nameMiddle
        // Hidden, the name fades where its icon is.
        let nameLeft = !isFolded ? left : isSelected ? left + metrics.icon + Self.afterIcon : icon.x - parts.name / 2
        subviews[0].place(at: icon, anchor: .center, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: nameLeft + parts.name / 2, y: line), anchor: .center, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: left + parts.width - parts.count / 2, y: line), anchor: .center, proposal: .unspecified)
    }

    /// The widths as drawn: the whole content's, the name's and the count's.
    private func parts(_ subviews: Subviews) -> (width: CGFloat, name: CGFloat, count: CGFloat) {
        let scale = metrics.textScale(folded: isFolded)
        let name = subviews[1].sizeThatFits(.unspecified).width * scale
        let count = subviews[2][IsAbsent.self] ? 0 : subviews[2].sizeThatFits(.unspecified).width * scale
        let counted = count > 0 ? Self.beforeCount + count : 0
        guard isFolded else { return (max(name + counted, metrics.icon), name, count) }
        return (metrics.icon + (isSelected ? Self.afterIcon + name : 0) + counted, name, count)
    }
}
