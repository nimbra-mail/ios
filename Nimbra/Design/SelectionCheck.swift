import SwiftUI

/// The circle before a thread's row while threads are being selected: empty, or filled in
/// the accent with the kit's check. Drawn only; the row says whether it is selected (a
/// trait, not this).
struct SelectionCheck: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            if isOn {
                Circle().fill(Color.accent)
                Icon(.check, size: Self.glyph)
                    .foregroundStyle(Color.onAccent)
            } else {
                Circle().strokeBorder(Color.borderStrong, lineWidth: Self.lineWidth)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .animation(.snappy(duration: 0.2), value: isOn)
        .accessibilityHidden(true)
    }

    static let size: CGFloat = 24
    private static let glyph: CGFloat = 14
    private static let lineWidth: CGFloat = 1.5
}

#Preview {
    HStack(spacing: 16) {
        SelectionCheck(isOn: false)
        SelectionCheck(isOn: true)
    }
    .padding()
}
