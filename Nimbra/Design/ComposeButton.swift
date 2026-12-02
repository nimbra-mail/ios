import SwiftUI

/// The kit's iPad/Compose Button: the brand gradient on Liquid Glass, 44 pt, with the
/// compose glyph, in the list column's bar.
struct ComposeButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(.compose)
                .foregroundStyle(Color.onAccent)
                .frame(width: GlassIconButton.size, height: GlassIconButton.size)
                .background(.brandButton.opacity(0.82), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("Compose"))
    }
}
