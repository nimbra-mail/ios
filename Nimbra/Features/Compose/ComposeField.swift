import SwiftUI

/// A composer row: its label in Subhead, then what is in it, with a line above. Every row
/// is the same height (46): its content gets a line as tall as an address chip, so From,
/// To, Cc, Bcc and Subject line up whether or not chips are in them.
struct ComposeField<Content: View>: View {
    let label: LocalizedStringKey
    var spacing: CGFloat = 12
    /// A tap anywhere on the row, its label included, does what a tap in it would: focus
    /// its field (Subject, To), or open its menu (From). What is in it keeps its own taps.
    var tap: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            Text(label)
                .nimbraText(.subhead)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 62, alignment: .leading)
            content
                .frame(maxWidth: .infinity, minHeight: Self.line, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, (Self.height - Self.line) / 2)
        .frame(minHeight: Self.height)
        .contentShape(.rect)
        .onTapGesture { tap?() }
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }

    /// A row's height, and the line its content is set on (an address chip's height).
    static var height: CGFloat { 46 }
    static var line: CGFloat { 28 }
}
