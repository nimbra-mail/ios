import SwiftUI

/// Behind the folded strip, up to the screen's top: the mail blurs and fades away as it
/// scrolls under, with no edge. The system's soft edge leaves it readable through the
/// strip's icons, and its firm one is a block with a line.
struct CategoryStripFade: View {
    /// How far under the strip the mail starts to fade.
    private static let reach: CGFloat = 30

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask { fade }
            Color.bgList
                .opacity(0.9)
                .mask { fade }
        }
        .padding(.bottom, -Self.reach)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Whole behind the strip, then gone over what is under it.
    private var fade: some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.reach + CategoryStripMetrics.below)
        }
    }
}
