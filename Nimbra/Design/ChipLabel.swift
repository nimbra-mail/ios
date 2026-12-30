import SwiftUI

/// The kit's Chip: a capsule with its title (and a glyph, or a count), selected in the
/// accent's tint. The split inbox's categories and Search's Trash and Spam switch.
struct ChipLabel: View {
    let title: Text
    var icon: NimbraIcon?
    /// A number after the title (unread); none at 0.
    var count = 0
    let isSelected: Bool
    /// A glyph after the title: what a tap does to it (a cross that takes it off).
    var trailing: NimbraIcon?

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Icon(icon, size: 14)
                    .foregroundStyle(isSelected ? Color.accent : Color.textTertiary)
            }
            title
                .nimbraText(.subheadMedium)
                .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
            if count > 0 {
                Text(count, format: .number)
                    .nimbraText(.caption)
                    .foregroundStyle(isSelected ? Color.accent : Color.textTertiary)
            }
            if let trailing {
                Icon(trailing, size: 14)
                    .foregroundStyle(isSelected ? Color.accent : Color.textTertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(isSelected ? Color.surfaceSelected : Color.surfaceHover, in: .capsule)
        .overlay(
            Capsule().strokeBorder(isSelected ? Color.accent.opacity(0.45) : Color.borderSubtle)
        )
        .animation(.smooth, value: isSelected)
    }
}
