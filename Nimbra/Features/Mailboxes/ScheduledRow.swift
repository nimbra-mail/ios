import SwiftUI

/// The kit's Thread Row for a Send later message: who it is to, when it goes, its subject and
/// the start of what it says. Until its draft is read (`preview`), the subject and time alone.
struct ScheduledRow: View {
    let item: ScheduledItem
    let preview: ScheduledPreview?
    @Environment(AppModel.self) private var app
    /// A list of several accounts: the row says which is its own, as `ThreadRow`.
    @Environment(\.listsEveryAccount) private var listsEveryAccount
    @AppStorage(ListLook.accountNamesKey) private var accountNames = ListLook.accountNamesByDefault

    var body: some View {
        let account = accountNames && listsEveryAccount ? app.account(item.account) : nil
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let person = preview?.people.first {
                    SenderAvatar(person: person, size: Self.avatarSize)
                } else if let account = app.account(item.account) {
                    // To no one yet, as a draft's row.
                    AvatarView(person: account.person, size: Self.avatarSize)
                }
            }
            .padding(.top, account == nil ? 0 : 3)
            VStack(alignment: .leading, spacing: 2) {
                if let account { RowAccountLine(account: account, time: item.time()) }
                HStack(spacing: 6) {
                    recipients
                        .nimbraText(.sender)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if account == nil {
                        Text(verbatim: item.time())
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .fixedSize()
                    }
                }
                Text(verbatim: MailThread.shownSubject(preview?.subject ?? item.subject))
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                if let snippet = preview?.snippet, !snippet.isEmpty {
                    Text(verbatim: snippet)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(account == nil ? 2 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private static let avatarSize: CGFloat = 40

    private var recipients: Text {
        guard let preview else { return Text("To: …") }
        guard !preview.people.isEmpty else { return Text("To: (no recipients)") }
        let names = preview.people.map(\.name).joined(separator: ", ")
        return Text("To: \(names)")
    }
}
