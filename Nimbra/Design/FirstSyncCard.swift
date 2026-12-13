import SwiftUI

/// The Mac's first-sync card (`bar_card`): "Loading Gmail for the first time…" and under
/// it a bar whose piece slides there and back, as no one knows how long the first download
/// takes. Floats where the toast does, above the tab bar, while no toast is up.
struct FirstSyncCard: View {
    let service: FirstSyncService
    /// Under it: the gap above the tab bar, as the toast's.
    var bottomGap = ToastView.gapAboveBar

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: service.line)
                .nimbraText(.footnote)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            SlidingBar()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background {
            // The Mac's popup shadow, 4 down and 8 of blur, cast by the card alone.
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.surfaceRaised)
                .shadow(color: Color.shadow, radius: 4, y: 4)
        }
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.borderStrong))
        .padding(.horizontal, 20)
        .padding(.bottom, bottomGap)
        // One element reading the line; it never takes VoiceOver's focus.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: service.line))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A 4 pt track (`surface/hover`) with a piece 30% wide in the primary fill (the text
/// colour in Mono, as the Mac's `bar_fill`) that goes from the start to the end and back
/// every 1.1 s, easing at each end. With Reduce Motion it stays still in the middle.
private struct SlidingBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.themeColors) private var themeColors

    private static let round: TimeInterval = 1.1
    private static let piece: CGFloat = 0.3

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let at = reduceMotion ? 0.5 : Self.position(at: context.date)
            GeometryReader { proxy in
                Capsule()
                    .fill(fill)
                    .frame(width: proxy.size.width * Self.piece)
                    .offset(x: proxy.size.width * (1 - Self.piece) * at)
            }
        }
        .frame(height: 4)
        .background(Color.surfaceHover, in: .capsule)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        themeColors == .mono ? AnyShapeStyle(Color.textPrimary) : AnyShapeStyle(.brand)
    }

    /// Where the piece is, from the start (0) to the end (1): there and back over one
    /// round, easing in and out as GPUI's `ease_in_out`.
    private static func position(at date: Date) -> CGFloat {
        let delta = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: round) / round
        let t = 1 - abs(2 * delta - 1)
        if t < 0.5 { return 2 * t * t }
        let x = -2 * t + 2
        return 1 - x * x / 2
    }
}
