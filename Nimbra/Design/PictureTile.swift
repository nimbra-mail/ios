import SwiftUI

/// A choice in Settings › Appearance shown as a small picture of what it does, its name
/// under it, the accent ring around the one picked: the colour themes (`ThemeTile`) and
/// Inbox zero's looks (`InboxZeroTile`).
struct PictureTile<Picture: View>: View {
    let name: Text
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let picture: Picture

    private let radius: CGFloat = 12

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture
                    .frame(height: 70)
                    .clipShape(.rect(cornerRadius: radius))
                    .overlay { ring }
                name
                    .nimbraText(.footnote)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The accent, 2 pt inside, on the one picked; else a hairline just outside, so it
    /// shows on light and dark pictures alike.
    @ViewBuilder
    private var ring: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: radius).strokeBorder(Color.accent, lineWidth: 2)
        } else {
            RoundedRectangle(cornerRadius: radius + 0.5).stroke(Color.borderStrong, lineWidth: 1).padding(-0.5)
        }
    }
}
