import SwiftUI

/// Settings › Composing › Send new messages from: the kit's Account Row with the account's
/// face, the title and its address, and the up-and-down mark; it opens a menu of the
/// accounts, the one picked checked. Shown only with more than one account, as on the Mac.
struct SendFromRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let current = app.accounts.first(where: \.isDefault) ?? app.accounts.first {
            Menu {
                Picker(selection: Binding {
                    current.id
                } set: { id in
                    Task { await app.sendNewMessagesFrom(id) }
                }) {
                    ForEach(app.accounts) { account in
                        Text(verbatim: account.email).tag(account.id)
                    }
                } label: {
                    Text("Send new messages from")
                }
            } label: {
                HStack(spacing: 12) {
                    AccountAvatar(account: current, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        // Wraps where a language says it at length (Russian), as the
                        // switches' titles do; the address keeps to one line.
                        Text("Send new messages from")
                            .nimbraText(.body)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(2)
                        Text(verbatim: current.email)
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }
}
