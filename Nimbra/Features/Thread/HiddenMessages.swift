import SwiftUI

/// The line standing in for a long conversation's middle messages (`Folding.hidden`), as
/// the Mac draws it: their senders' faces, overlapping, how many there are and who from. A
/// tap shows them, folded.
struct HiddenMessages: View {
    let messages: ArraySlice<Message>
    let reveal: () -> Void

    var body: some View {
        let senders = Folding.senders(messages)
        Button(action: reveal) {
            HStack(spacing: 10) {
                HStack(spacing: -8) {
                    ForEach(senders.prefix(3), id: \.email) { person in
                        let message = messages.first { $0.from.email == person.email }
                        SenderAvatar(
                            person: person, authenticity: message?.authenticity ?? .unknown,
                            ownCopy: message?.ownCopy ?? false, size: 24
                        )
                        .padding(2)
                        .background(Color.bgList, in: .circle)
                    }
                }
                .padding(-2)
                Text("\(messages.count) hidden messages")
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize()
                Text("from \(Folding.names(senders))")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Icon(.updown, size: 14)
                    .foregroundStyle(Color.textFaint)
            }
            .lineLimit(1)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows the hidden messages"))
    }
}
