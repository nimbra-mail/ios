import SwiftUI

/// The kit's Thread Row for a Send later message: who it is to, when it goes, its subject and
/// the start of what it says. Until its draft is read (`preview`), the subject and time alone.
struct ScheduledRow: View {
    let item: ScheduledItem
    let preview: ScheduledPreview?
    @Environment(AppModel.self) private var app
    /// A list of several accounts: with account colours on, the row is marked with its own.
    @Environment(\.listsEveryAccount) private var listsEveryAccount
    @AppStorage(ListLook.accountColorsKey) private var accountColors = ListLook.accountColorsByDefault

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let person = preview?.people.first {
                SenderAvatar(person: person, size: Self.avatarSize)
            } else if let account = app.account(item.account) {
                // To no one yet, as a draft's row.
                AvatarView(person: account.person, size: Self.avatarSize)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    recipients
                        .nimbraText(.sender)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: item.time())
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize()
                }
                Text(verbatim: MailThread.shownSubject(preview?.subject ?? item.subject))
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                if let snippet = preview?.snippet, !snippet.isEmpty {
                    Text(verbatim: snippet)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .leading) { accountStripe }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private static let avatarSize: CGFloat = 40
    private static let accountStripeWidth: CGFloat = 3

    private var recipients: Text {
        guard let preview else { return Text("To: …") }
        guard !preview.people.isEmpty else { return Text("To: (no recipients)") }
        let names = preview.people.map(\.name).joined(separator: ", ")
        return Text("To: \(names)")
    }

    /// Its account's colour, as `ThreadRow` marks its own.
    @ViewBuilder private var accountStripe: some View {
        if accountColors, listsEveryAccount, let tint = Color(engineHex: app.accountStripe(item.account)) {
            Rectangle()
                .fill(tint)
                .frame(width: Self.accountStripeWidth)
                .accessibilityHidden(true)
        }
    }
}
