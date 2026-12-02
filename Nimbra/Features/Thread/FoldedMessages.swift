import SwiftUI

/// The iPad's folded messages: one rounded card, a row each. Tapping one opens it in full.
/// (The iPhone's fold to lines in place: `MessageView`.)
struct FoldedMessages: View {
    let messages: [Message]
    let thread: MailThread.ID
    let expand: (Message) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                Button { expand(message) } label: { cardRow(message) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Shows the whole message"))
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
                    }
            }
        }
        .background(Color.surfaceHover, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.borderSubtle) }
        .clipShape(.rect(cornerRadius: 16))
    }

    /// A message in the card: its avatar, the sender over the start of its text, its time.
    private func cardRow(_ message: Message) -> some View {
        HStack(spacing: 10) {
            SenderAvatar(person: message.from, authenticity: message.authenticity, ownCopy: message.ownCopy, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: app.shownFrom(message, in: thread))
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: message.preview)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: MailDate.short(message.date))
                .nimbraText(.caption)
                .foregroundStyle(Color.textFaint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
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
