import SwiftUI

/// 08 · Settings · Addresses: the addresses an account sends from, its own first ("Main"),
/// then its aliases. A Gmail account lists Gmail's "Send mail as" ones, changed in Gmail;
/// any account can have addresses typed in here (New address), removed with a swipe.
struct AddressesView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// The row swiped open, by address.
    @State private var openRow: String?

    var body: some View {
        if let account = app.accounts.first(where: { $0.id == accountID }) {
            SettingsScreen(title: Text("Addresses")) {
                SectionHeader("SEND FROM")
                GroupCard {
                    AddressRow(address: account.email, name: account.person.name, value: Text("Main"), divider: false)
                    ForEach(account.aliases, id: \.address) { alias in
                        aliasRow(alias, in: account)
                    }
                    if account.kind == .gmail {
                        Button { openURL(Self.gmailSendAs(account)) } label: {
                            ListRow(Text("Open Gmail settings"), icon: .settings, titleColor: .accentColor)
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink(value: SettingsRoute.newAddress(account.id)) {
                            ListRow(Text("New address"), icon: .plus, titleColor: .accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                footnote(account)
            }
            .task { if account.kind == .gmail || account.kind == .jmap { await app.refreshListedAliases() } }
        }
    }

    private func footnote(_ account: Account) -> GroupFootnote {
        switch account.kind {
        case .gmail:
            GroupFootnote("These come from Send mail as in Gmail and stay in step with it. Gmail checks that an address is yours first, and Nimbra picks it up when it is ready.")
        case .jmap:
            GroupFootnote("Addresses from your mail service’s identities stay in step with it and are changed there. Mail from an address typed here goes out through this account’s server, so the server has to allow it. Swipe left on one to remove it.")
        case .microsoft, .imap:
            GroupFootnote("Mail from these addresses goes out through this account’s server, so the server has to allow them. Swipe left on an address to remove it.")
        }
    }

    /// Where a listed alias comes from, on its row.
    private func source(_ alias: Account.Alias, in account: Account) -> Text? {
        if alias.fromGmail { return Text("From Gmail") }
        if alias.fromServer { return account.isFastmail ? Text("From Fastmail") : Text("From server") }
        return nil
    }

    /// A Gmail alias or a JMAP identity stays until it is removed at the provider; a typed
    /// one is removed here with a swipe (or VoiceOver's action).
    @ViewBuilder
    private func aliasRow(_ alias: Account.Alias, in account: Account) -> some View {
        let row = AddressRow(address: alias.address, name: alias.name, value: source(alias, in: account))
        if alias.isListed {
            row
        } else {
            row
                // Opaque over the buttons as it slides: the card's own fill on the sheet's.
                .background(Color.surfaceHover)
                .background(Color.surfaceRaised)
                .swipeRow(
                    id: alias.address,
                    openRow: $openRow,
                    trailing: [
                        SwipeAction(
                            id: "remove", icon: .trash, title: "Remove",
                            accessibilityName: "Remove address", role: .destructive
                        ) {
                            Task { await app.removeAlias(alias.address, from: account.id) }
                        },
                    ],
                    fullSwipeTrailing: true
                )
        }
    }

    /// Gmail's Accounts settings, where Send mail as is, for this account.
    private static func gmailSendAs(_ account: Account) -> URL {
        let user = account.email.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "0"
        return URL(string: "https://mail.google.com/mail/u/\(user)/#settings/accounts")
            ?? URL(string: "https://mail.google.com/mail/u/0/#settings/accounts")!
    }
}

/// An address the account sends from (the kit's Account Row without a photo): the address,
/// the name it goes with, and what it is on the right.
private struct AddressRow: View {
    let address: String
    let name: String
    let value: Text?
    var divider = true

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: address)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .truncationMode(.middle)
                if !name.isEmpty {
                    Text(verbatim: name)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value { ListRowValue(value) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 63)
        .overlay(alignment: .top) {
            if divider { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { AddressesView(accountID: SampleData.work.id) }
        .environment(AppModel.sample())
}
