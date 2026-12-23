import SwiftUI

/// A card in amber for something to decide on: a key that changed, a message that cannot be
/// encrypted.
struct WarningCard<Content: View>: View {
    var spacing: CGFloat = 12
    var padding: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Color.accentAmber.opacity(0.10), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentAmber.opacity(0.25)))
    }
}

/// A small button on a card: in the accent's tint for what the card is for, plain otherwise.
struct PillButton: View {
    let title: Text
    var isAccent = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            title
                .nimbraText(.subheadMedium)
                .foregroundStyle(isAccent ? Color.accent : Color.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isAccent ? Color.accent.opacity(0.16) : Color.surfaceHover, in: .rect(cornerRadius: 16))
                // 44 pt to the finger, whatever the pill's own height.
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
    }
}
