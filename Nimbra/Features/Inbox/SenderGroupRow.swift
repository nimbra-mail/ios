import SwiftUI

/// A group's row: the Thread Row with the avatar and name of whom its conversations are
/// with, how many there are, and the subjects of the newest two. It opens the group, and
/// does nothing to the mail: no swipes, menu or check.
struct SenderGroupRow: View {
    let ref: SenderGroupRef
    /// Two or more, newest first.
    let threads: [MailThread]
    @Environment(AppModel.self) private var app
    @Environment(\.listsEveryAccount) private var listsEveryAccount
    @AppStorage(ListLook.accountNamesKey) private var accountNames = ListLook.accountNamesByDefault

    private static let avatarSize: CGFloat = 40

    /// The account the row names, as `ThreadRow`: in a list of several, when all the group's
    /// mail is of one.
    private var namedAccount: Account? {
        guard accountNames, listsEveryAccount, Set(threads.map(\.id.account)).count == 1 else { return nil }
        return app.account(threads[0].id.account)
    }

    var body: some View {
        let newest = threads[0]
        let sender = ref.sender
        let more = app.hasOlderMail(ref)
        let person = app.groupPerson(sender, in: threads)
        let unread = threads.contains(where: \.isUnread)
        let account = namedAccount
        let time = MailDate.short(newest.date)
        let drop: CGFloat = account == nil ? 0 : 3
        HStack(alignment: .top, spacing: 12) {
            SenderAvatar(
                person: person,
                authenticity: newest.sender?.email.caseInsensitiveCompare(sender) == .orderedSame ? newest.authenticity : .unknown,
                size: Self.avatarSize
            )
            .padding(.top, drop)
            VStack(alignment: .leading, spacing: 2) {
                if let account { RowAccountLine(account: account, time: time) }
                HStack(spacing: 6) {
                    Text(verbatim: person.name)
                        .nimbraText(.sender)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: threads.count.formatted() + (more ? "+" : ""))
                        .accessibilityLabel(more ? Text("\(threads.count) or more") : Text(threads.count, format: .number))
                        .nimbraText(.caption)
                        .foregroundStyle(Color.textTertiary)
                    Icon(.next, size: 14)
                        .foregroundStyle(Color.textTertiary)
                        .accessibilityHidden(true)
                    Spacer(minLength: 4)
                    if account == nil {
                        Text(verbatim: time)
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                    }
                }
                Text(verbatim: newest.shownSubject)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text(verbatim: threads[1].shownSubject)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .topLeading) {
            if unread {
                Circle()
                    .fill(Color.accent)
                    .frame(width: 7, height: 7)
                    .offset(x: 7, y: 29 + drop)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens a list"))
        .accessibilityValue(unread ? Text("Unread") : Text(verbatim: ""))
    }
}
