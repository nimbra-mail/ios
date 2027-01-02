import SwiftUI
import WidgetKit

/// The newest mail of every account: three conversations in a medium widget, six in a large
/// one, there under their Spaces or accounts unless it is set to mix them.
struct InboxView: View {
    let snapshot: WidgetSnapshot
    let space: String?
    /// The conversation just done, while Undo is offered.
    let held: WidgetSnapshot.Held?
    /// The Spaces to lay it out by; none to go by account.
    let places: [WidgetSnapshot.Account]
    let isTogether: Bool
    @Environment(\.widgetFamily) private var family

    private var isLarge: Bool { family == .systemLarge }
    private var room: Int { isLarge ? 6 : 3 }

    var body: some View {
        let groups = isLarge && !isTogether ? WidgetGroups(snapshot, places: places, room: room) : nil
        if snapshot.conversations.isEmpty {
            empty
        } else if let groups, !groups.groups.isEmpty {
            grouped(groups)
        } else {
            list
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer()
            Text(verbatim: "Inbox Zero.")
                .font(.nimbra(17, bold: true))
                .foregroundStyle(Ink.onSky)
            if let space { SpaceName(name: space) }
            if let held { UndoLine(held: held, said: Ink.onSkySecond, button: Ink.onSky) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            WidgetSun(size: 44)
                .padding(.trailing, isLarge ? 50 : 40)
                .padding(.top, isLarge ? 50 : 14)
                .accessibilityHidden(true)
        }
    }

    /// Where a tap on a heading goes.
    private func link(_ heading: WidgetSnapshot.Account) -> WidgetLink {
        places.isEmpty ? .account(heading.id) : .space(heading.id)
    }

    private func account(of conversation: WidgetSnapshot.Conversation) -> WidgetSnapshot.Account? {
        snapshot.accounts.first { $0.id == conversation.id.account }
    }

    /// Under a Space with several accounts, the one it is in.
    private func accountInPlace(of conversation: WidgetSnapshot.Conversation) -> WidgetSnapshot.Account? {
        guard !places.isEmpty, let own = account(of: conversation) else { return nil }
        return snapshot.accounts.count { $0.space == own.space } > 1 ? own : nil
    }

    /// In a list of all: its Space, or its account.
    private func place(of conversation: WidgetSnapshot.Conversation) -> WidgetSnapshot.Account? {
        guard snapshot.accounts.count > 1, let own = account(of: conversation) else { return nil }
        return places.first { $0.id == own.space } ?? own
    }

    // MARK: Under their Spaces or accounts

    private func grouped(_ all: WidgetGroups) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(all.groups, id: \.account.id) { group in
                if group.account.id != all.groups.first?.account.id {
                    // Without accounts below, their place is kept for Undo: nothing moves under
                    // the finger as it comes and goes.
                    Spacer(minLength: 4).frame(maxHeight: all.rest.isEmpty ? 12 : 20)
                }
                Opens(link(group.account)) { heading(group.account) }
                ForEach(group.conversations) { conversation in
                    ConversationLine(conversation: conversation, account: accountInPlace(of: conversation), isLarge: true, face: 28)
                        .frame(minHeight: 32, maxHeight: 42)
                }
            }
            Spacer(minLength: 0)
            if let held {
                UndoLine(held: held, said: Ink.second, button: Ink.accent)
            } else if !all.rest.isEmpty {
                rest(all.rest)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func heading(_ account: WidgetSnapshot.Account) -> some View {
        HStack(spacing: 6) {
            AccountLetter(account: account, size: 16)
            Text(verbatim: account.short)
                .font(.nimbra(12, bold: true))
                .foregroundStyle(Ink.first)
            Spacer(minLength: 4)
            if account.unread > 0 {
                Text(account.unread, format: .number)
                    .font(.nimbra(12))
                    .monospacedDigit()
                    .foregroundStyle(Ink.second)
                    .contentTransition(.numericText())
            }
        }
        .lineLimit(1)
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(account.name), \(String(localized: "\(account.unread) unread"))"))
        .accessibilityAddTraits(.isHeader)
    }

    private func rest(_ accounts: [WidgetSnapshot.Account]) -> some View {
        HStack(spacing: 14) {
            ForEach(accounts.prefix(2)) { account in
                Opens(link(account)) {
                    HStack(spacing: 5) {
                        AccountLetter(account: account, size: 16)
                        Text(verbatim: account.short)
                            .foregroundStyle(Ink.second)
                        Text(account.unread, format: .number)
                            .font(.nimbra(12, bold: true))
                            .monospacedDigit()
                            .foregroundStyle(Ink.first)
                            .layoutPriority(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(account.name), \(String(localized: "\(account.unread) unread"))"))
                }
            }
            if accounts.count > 2 {
                Text(verbatim: "+\(accounts.count - 2)")
                    .foregroundStyle(Ink.second)
            }
        }
        .font(.nimbra(12))
        .lineLimit(1)
        .frame(height: 18)
    }

    // MARK: All together

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                WidgetHeading(title: "Inbox", space: space)
                Spacer()
                if let held {
                    UndoLine(held: held, said: Ink.second, button: Ink.accent).padding(.trailing, -5)
                } else if snapshot.unread > 0 {
                    Text("\(snapshot.unread) unread")
                        .font(.nimbra(12))
                        .foregroundStyle(Ink.second)
                        .contentTransition(.numericText())
                }
            }
            .lineLimit(1)
            .frame(height: 18)
            .padding(.bottom, isLarge ? 6 : 2)
            let shown = snapshot.conversations.prefix(room)
            ForEach(shown) { conversation in
                ConversationLine(
                    conversation: conversation, account: place(of: conversation),
                    isLarge: isLarge, face: isLarge ? 34 : 28
                )
                .frame(minHeight: 30, maxHeight: isLarge ? 54 : 40)
            }
            // A full widget shares out its height; the few rows of another stay at the top.
            if shown.count < room { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
