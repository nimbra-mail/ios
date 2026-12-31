import SwiftUI

/// The day before anything is known of it: the place of a few events, breathing.
struct CalendarLoading: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFaint = false

    var body: some View {
        VStack(spacing: 14) {
            ForEach([56, 110, 56], id: \.self) { height in
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.surfaceSelected)
                    .frame(height: CGFloat(height))
            }
        }
        .padding(.leading, FloatingChrome.margin + DayTimeline.labelWidth)
        .padding(.trailing, FloatingChrome.margin)
        .padding(.top, 16)
        .opacity(isFaint ? 0.45 : 1)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { isFaint = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading…"))
    }
}
