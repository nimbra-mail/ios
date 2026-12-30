import SwiftUI

extension View {
    /// The inbox's boxes over its list, on the list's scroll view: open at its top, folded to
    /// a line once it scrolls. The list starts with a `CategoryStripRoom`.
    /// `width`: the strip's own, when it is narrower than the list.
    func categoryStrip(isShown: Bool, width: CGFloat? = nil) -> some View {
        modifier(CategoryStripBar(isShown: isShown, width: width))
    }
}

private struct CategoryStripBar: ViewModifier {
    let isShown: Bool
    let width: CGFloat?
    @State private var isFolded = false
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20
    @ScaledMetric private var icon = CategoryStripMetrics.iconSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Reach { case top, between, scrolled }

    func body(content: Content) -> some View {
        let metrics = CategoryStripMetrics(line: line, icon: icon)
        content
            .onScrollGeometryChange(for: Reach.self) { geometry in
                let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
                return scrolled <= 4 ? .top : scrolled > 28 ? .scrolled : .between
            } action: { _, reach in
                // In between it stays as it is, so it never flickers around one point.
                guard reach != .between, isFolded != (reach == .scrolled) else { return }
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.3)) {
                    isFolded = reach == .scrolled
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) {
                if isShown {
                    CategoryStrip(isFolded: isFolded, metrics: metrics)
                        .frame(width: width)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, CategoryStripMetrics.above - CategoryStripMetrics.touchMargin)
                        // Always the folded height: open, the strip hangs over the list's room.
                        .frame(height: CategoryStripMetrics.above + metrics.folded + CategoryStripMetrics.below, alignment: .top)
                        .background { CategoryStripFade(isShown: isFolded) }
                }
            }
    }
}

/// The space at the top of a list for the open strip hanging over it.
struct CategoryStripRoom: View {
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20
    @ScaledMetric private var icon = CategoryStripMetrics.iconSize

    var body: some View {
        Color.clear.frame(height: CategoryStripMetrics(line: line, icon: icon).room)
    }
}
