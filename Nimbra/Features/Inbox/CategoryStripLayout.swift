import SwiftUI

/// The boxes side by side. While they fit in `room` they share it, evenly spaced; when they
/// do not, each keeps some air and the strip is wider than the screen, to be scrolled.
struct CategoryStripLayout: Layout {
    let room: CGFloat
    /// Between the strip and the screen's edge.
    let margin: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = Self.widths(subviews.map { $0.sizeThatFits(.unspecified).width }, room: room, margin: margin)
        return CGSize(width: widths.reduce(0, +), height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = Self.widths(subviews.map { $0.sizeThatFits(.unspecified).width }, room: room, margin: margin)
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }

    /// The least air around a box's content while all fit.
    nonisolated static let tight: CGFloat = 10
    /// What each gets when they do not fit.
    nonisolated static let loose: ClosedRange<CGFloat> = 24...44

    /// Each box's width, for contents this wide. Too wide together, their air is chosen so
    /// the screen's edge cuts through one: it shows there is more to scroll to.
    nonisolated static func widths(_ contents: [CGFloat], room: CGFloat, margin: CGFloat) -> [CGFloat] {
        guard !contents.isEmpty else { return [] }
        let share = (room - contents.reduce(0, +)) / CGFloat(contents.count)
        if share >= tight { return contents.map { $0 + share } }
        let edge = room + margin
        let air = stride(from: loose.lowerBound, through: loose.upperBound, by: 2).first { cuts(contents, air: $0, at: edge) }
        return contents.map { $0 + (air ?? loose.lowerBound) }
    }

    /// Whether `edge` falls well inside a box's content.
    private nonisolated static func cuts(_ contents: [CGFloat], air: CGFloat, at edge: CGFloat) -> Bool {
        var x: CGFloat = 0
        for content in contents {
            let start = x + air / 2
            if edge > start + 12, edge < start + content - 16 { return true }
            x += content + air
        }
        return false
    }
}
