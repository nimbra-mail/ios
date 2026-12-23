import NimbraCore
import SwiftUI
import UIKit

/// The details card under an open message's header (03 · Thread · Details): From, To, Cc,
/// Bcc (on the account's own messages), Reply-To and the date. Each label sits in a 64 pt
/// column beside its value, and each person is a name over an address, so long addresses
/// never run into each other. Long-pressing an address offers to copy it, and for someone
/// else, to find their mail (Find related, as on the Mac); on the sender, also to copy a
/// link to the message and to pick the colour behind their initials.
struct MessageDetails: View {
    let message: Message
    /// The thread it is in, whose account Find related searches.
    let thread: MailThread.ID
    /// The sender's avatar is their picture: there are no initials to colour.
    var showsPicture = false
    @Environment(AppModel.self) private var app
    @State private var isPickingColor = false

    /// The kit's spacing: between fields, between people in one field, label to value.
    private static let fieldSpacing: CGFloat = 14
    private static let personSpacing: CGFloat = 8
    private static let labelWidth: CGFloat = 64
    private static let labelGap: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: Self.fieldSpacing) {
            row(Text("From")) { person(message.from, isSender: true) }
            if !message.to.isEmpty {
                row(Text("To")) { people(message.to) }
            }
            if !message.cc.isEmpty {
                row(Text("Cc")) { people(message.cc) }
            }
            if !message.bcc.isEmpty {
                row(Text("Bcc")) { people(message.bcc) }
            }
            if let replyTo = message.replyTo {
                row(Text("Reply-To")) { person(replyTo) }
            }
            row(Text("Date")) {
                Text(message.date, format: .dateTime.weekday(.wide).month(.abbreviated).day().year().hour().minute())
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textPrimary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceHover, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.borderSubtle))
        .sheet(isPresented: $isPickingColor) { AvatarColorSheet(message: message) }
    }

    /// A label on the first line of its value (Subhead's 20 pt), then the value.
    private func row<Value: View>(_ label: Text, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .top, spacing: Self.labelGap) {
            label
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
                .lineLimit(1)
                .frame(width: Self.labelWidth, height: 20, alignment: .leading)
            VStack(alignment: .leading, spacing: Self.personSpacing) { value() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func people(_ people: [Person]) -> some View {
        ForEach(Array(people.enumerated()), id: \.offset) { _, someone in
            person(someone)
        }
    }

    /// A name over its address, or the address alone in the name's place; "(you)" after
    /// the account's own.
    private func person(_ person: Person, isSender: Bool = false) -> some View {
        let isMine = app.isOwnAddress(person.email)
        let named = !person.name.isEmpty && person.name != person.email
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: named ? person.name : person.email)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                if isMine {
                    Text("(you)")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize()
                }
            }
            if named {
                Text(verbatim: person.email)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .contentShape(.rect)
        .contextMenu {
            Button {
                UIPasteboard.general.string = person.email
            } label: {
                Label { Text("Copy address") } icon: { Icon(.copy) }
            }
            if isSender { senderItems }
            if !isMine {
                RelatedMailItems(id: thread, only: [.from, .with], person: person.email)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The sender's own items: a link to this message, and the colour behind their initials.
    @ViewBuilder
    private var senderItems: some View {
        if let link = messageLink(messageId: message.id) {
            Button { app.copyLink(link) } label: {
                Label { Text("Copy Nimbra link") } icon: { Icon(.link) }
            }
        }
        if !showsPicture, message.from.email.contains("@") {
            Button { isPickingColor = true } label: {
                Label { Text("Avatar color") } icon: { Icon(.palette) }
            }
        }
    }
}
