import SwiftUI

/// Folded messages, one line each, as on the Mac. Tapping one opens it in full.
struct FoldedMessages: View {
    let messages: [Message]
    let thread: MailThread.ID
    let expand: (Message) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            ForEach(messages, id: \.id) { message in
                Button { expand(message) } label: { line(message) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Shows the whole message"))
            }
        }
        // The line after the last one closes the run, as each line's own opens it.
        .overlay(alignment: .bottom) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
    }

    /// A message folded to one line, as on the Mac: its avatar (as large as an open
    /// message's, so the names line up), the sender and the start of its text side by
    /// side, its time and the fold arrow, under a line the width of the conversation.
    private func line(_ message: Message) -> some View {
        HStack(spacing: 10) {
            SenderAvatar(person: message.from, authenticity: message.authenticity, ownCopy: message.ownCopy, size: 36)
            HStack(spacing: 8) {
                Text(verbatim: app.shownFrom(message, in: thread))
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textSecondary)
                    .layoutPriority(1)
                Text(verbatim: message.preview)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: MailDate.short(message.date))
                .nimbraText(.caption)
                .foregroundStyle(Color.textFaint)
            FoldMark(isOpen: false)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The fold arrow after a message's time: down while folded, turned up while open.
struct FoldMark: View {
    let isOpen: Bool

    var body: some View {
        Icon(.down, size: 14)
            .foregroundStyle(Color.textFaint)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
    }
}
