import SwiftUI

/// Wraps its text into lines of about the same length, as the Mac balances a subject: the
/// narrowest width that keeps the line count it has at the full width, but never under
/// four fifths of the room, so a long title reads wide rather than as a tall block. The
/// view keeps the full width; only the text's own is narrowed.
struct BalancedLines: Layout {
    /// Lines fill at least this much of the room.
    var leastFraction: CGFloat = 0.8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let width = proposal.width ?? text.sizeThatFits(.unspecified).width
        return CGSize(width: width, height: text.sizeThatFits(ProposedViewSize(width: balanced(text, in: width), height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        let width = balanced(text, in: bounds.width)
        text.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: width, height: bounds.height))
    }

    /// The narrowest width, down to `leastFraction` of `width`, at which the text is no
    /// taller than at `width`: a binary search to the point.
    private func balanced(_ text: LayoutSubview, in width: CGFloat) -> CGFloat {
        let height = text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        var low = (width * leastFraction).rounded(.down)
        var high = width
        while high - low > 1 {
            let middle = ((low + high) / 2).rounded(.down)
            if text.sizeThatFits(ProposedViewSize(width: middle, height: nil)).height > height {
                low = middle
            } else {
                high = middle
            }
        }
        return high
    }
}
