import SwiftUI

/// How much of something has gone, as a ring (Figma: Action queue · Toast, the ring
/// before "Moving 600 to Receipts"): the accent over a faint track, filling clockwise from
/// the top. VoiceOver reads the percentage.
struct ProgressRing: View {
    /// 0 to 1.
    let progress: Double
    var size: CGFloat = 18

    var body: some View {
        let shown = min(max(progress, 0), 1)
        ZStack {
            Circle()
                .stroke(Color.borderStrong, lineWidth: Self.lineWidth)
            Circle()
                // A sliver at first, so the ring shows it has started.
                .trim(from: 0, to: max(shown, Self.least))
                .stroke(Color.accent, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(Self.lineWidth / 2)
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.3), value: shown)
        .accessibilityElement()
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text(shown, format: .percent.precision(.fractionLength(0))))
    }

    private static let lineWidth: CGFloat = 2
    private static let least = 0.08
}

#Preview {
    HStack(spacing: 16) {
        ProgressRing(progress: 0)
        ProgressRing(progress: 0.4)
        ProgressRing(progress: 1)
    }
    .padding()
}
