import SwiftUI

/// Behind the folded strip, up to the screen's top: the mail slides under it blurred, seen
/// but not read, and fades with no edge. The system's soft edge leaves it readable through
/// the strip's icons, and its firm one is a block with a line.
struct CategoryStripFade: View {
    let isShown: Bool
    /// How far under the strip the mail starts to fade.
    private static let reach: CGFloat = 30

    var body: some View {
        ZStack {
            LightBlur(amount: 0.2, isShown: isShown)
                .mask { fade }
            Color.bgList
                .opacity(0.45)
                .mask { fade }
        }
        .opacity(isShown ? 1 : 0)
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
