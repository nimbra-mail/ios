import SwiftUI

extension View {
    /// The top bar's blur on a scroll view: soft at rest, firmer once the list scrolls under
    /// the bar, so its title and buttons read over any row (as a thread's bar does with
    /// its subject). `firms` off, it stays soft: under a taller bar the firm one is a block.
    func scrolledBarBlur(firms: Bool = true) -> some View {
        modifier(ScrolledBarBlur(firms: firms))
    }
}

private struct ScrolledBarBlur: ViewModifier {
    let firms: Bool
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 1
            } action: { _, scrolled in
                isScrolled = scrolled
            }
            .scrollEdgeEffectStyle(isScrolled && firms ? .hard : .soft, for: .top)
    }
}
