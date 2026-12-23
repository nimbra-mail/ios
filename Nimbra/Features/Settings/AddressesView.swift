import SwiftUI

/// 08 · Settings · Addresses: the addresses an account sends from, its own first ("Main"),
/// then its aliases. A Gmail account lists Gmail's "Send mail as" ones, changed in Gmail;
/// any account can have addresses typed in here (New address), removed with a swipe.
/// Each opens its own screen (`AddressView`): how it is sent and its signature. Always Bcc
/// is under them.
struct AddressesView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// The row swiped open, by address.
    @State private var openRow: String?

    var body: some View {
        if let account = app.allAccounts.first(where: { $0.id == accountID }) {
            SettingsScreen(title: Text("Addresses")) {
                SectionHeader("SEND FROM")
                GroupCard {
                    NavigationLink(value: SettingsRoute.address(account.id, account.email)) {
                        AddressRow(address: account.email, detail: ownDetail(account), value: Text("Main"), divider: false)
                    }
                    .buttonStyle(.plain)
                    ForEach(account.aliases, id: \.address) { alias in
                        aliasRow(alias, in: account)
                    }
                    if account.kind == .gmail {
                        Button { openURL(Self.gmailSendAs(account)) } label: {
                            ListRow(Text("Open Gmail settings"), icon: .settings, titleColor: .accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink(value: SettingsRoute.newAddress(account.id)) {
                            ListRow(Text("New address"), icon: .plus, titleColor: .accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                footnote(account)
                GroupCard { AlwaysBccRow(account: account, divider: false) }
            }
            .task { if account.kind == .gmail || account.kind == .jmap { await app.refreshListedAliases() } }
        }
    }

    private func footnote(_ account: Account) -> GroupFootnote {
        switch account.kind {
        case .gmail:
            GroupFootnote("These come from Send mail as in Gmail and stay in step with it. Tap an address to see how Gmail sends it and choose the signature it starts with.")
        case .jmap:
            GroupFootnote("Addresses from your mail service’s identities stay in step with it and are changed there. Mail from an address typed here goes out through this account’s server, so the server has to allow it. Swipe left on one to remove it.")
        case .microsoft, .imap:
            GroupFootnote("Mail from these addresses goes out through this account’s server, so the server has to allow them. Swipe left on an address to remove it.")
        }
    }

    /// Under the account's own address: where its replies go, else who it is.
    private func ownDetail(_ account: Account) -> Text {
        account.replyTo.isEmpty ? Text(verbatim: account.person.name) : Text("Replies go to \(account.replyTo)")
    }

    /// Under an alias: a warning when its mail may be treated as spam, else its name.
    private func detail(_ alias: Account.Alias) -> (Text, Color)? {
        if alias.unaligned { return (Text("May be treated as spam"), .accentAmber) }
        return alias.name.isEmpty ? nil : (Text(verbatim: alias.name), .textTertiary)
    }

    /// Where a listed alias comes from, on its row: the server Gmail sends it through, or
    /// Gmail itself.
    private func source(_ alias: Account.Alias, in account: Account) -> Text? {
        if !alias.relay.isEmpty { return Text("Via \(alias.relay)") }
        if alias.fromGmail { return Text("From Gmail") }
        if alias.fromServer { return account.isFastmail ? Text("From Fastmail") : Text("From server") }
        return nil
    }

    /// A Gmail alias or a JMAP identity stays until it is removed at the provider; a typed
    /// one is removed here with a swipe (or VoiceOver's action).
    @ViewBuilder
    private func aliasRow(_ alias: Account.Alias, in account: Account) -> some View {
        let detail = detail(alias)
        let row = NavigationLink(value: SettingsRoute.address(account.id, alias.address)) {
            AddressRow(address: alias.address, detail: detail?.0, detailColor: detail?.1 ?? .textTertiary, value: source(alias, in: account))
        }
        .buttonStyle(.plain)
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
    static func gmailSendAs(_ account: Account) -> URL {
        let user = account.email.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "0"
        return URL(string: "https://mail.google.com/mail/u/\(user)/#settings/accounts")
            ?? URL(string: "https://mail.google.com/mail/u/0/#settings/accounts")!
    }
}

/// An address the account sends from (the kit's Account Row without a photo): the address,
/// a line under it (its name, where replies go, or a warning), what it is on the right, and
/// the chevron that opens it.
private struct AddressRow: View {
    let address: String
    let detail: Text?
    var detailColor: Color = .textTertiary
    let value: Text?
    var divider = true

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: address)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .truncationMode(.middle)
                if let detail {
                    detail
                        .nimbraText(.footnote)
                        .foregroundStyle(detailColor)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value { ListRowValue(value) }
            ListRowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 63)
        .contentShape(.rect)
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
