import SwiftUI

/// The kit's Pill: a label's name after a small dot (violet, or the label's colour; an
/// account's tone in All inboxes, rose for a draft), or after a mailbox's glyph (where a search result is).
struct LabelPill: View {
    let name: String
    var dot = Color.accent
    /// In the dot's place: the mailbox's glyph, as the Mac's search shows where a result is.
    var icon: NimbraIcon?

    var body: some View {
        HStack(spacing: icon == nil ? 6 : 4) {
            if let icon {
                Icon(icon, size: 11)
                    .foregroundStyle(Color.textTertiary)
            } else {
                Circle()
                    .fill(dot)
                    .frame(width: 6, height: 6)
            }
            Text(verbatim: name)
                .nimbraText(.caption)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.surfaceHover, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.borderSubtle))
    }
}
