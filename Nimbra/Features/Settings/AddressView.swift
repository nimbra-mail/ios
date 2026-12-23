import SwiftUI

/// 08 · Settings · Address: one address an account sends from. Sending says how Gmail
/// sends it (itself or through the address's own server), where replies go and whether new
/// messages start from it, with a warning (the app's callout) when its mail may be
/// treated as spam. Signature chooses what its mail starts with: for an alias the
/// account's default, none or one of the account's signatures; for the account's own
/// address, the account's default. Gmail's
/// own signature for it can be taken in.
struct AddressView: View {
    let accountID: Account.ID
    let address: String
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// What its mail starts with; nil until it is read.
    @State private var choice: AddressSignature?

    var body: some View {
        if let account = app.allAccounts.first(where: { $0.id == accountID }) {
            let alias = account.alias(address)
            SettingsScreen(title: Text(verbatim: address)) {
                sending(account, alias: alias)
                signature(account, alias: alias)
            }
            .task(id: app.signatures[accountID]) {
                if app.signatures[accountID] == nil { await app.loadSignatures(accountID) }
                choice = await app.addressSignature(address, in: account)
            }
        }
    }

    // MARK: Sending

    @ViewBuilder
    private func sending(_ account: Account, alias: Account.Alias?) -> some View {
        let gmail = account.kind == .gmail
        let replyTo = alias?.replyTo ?? account.replyTo
        if gmail || !replyTo.isEmpty {
            SectionHeader("SENDING")
            GroupCard {
                if gmail {
                    ListRow(Text("Sent by"), divider: false) {
                        ListRowValue(alias.map { $0.relay.isEmpty ? Text("Gmail") : Text(verbatim: $0.relay) } ?? Text("Gmail"))
                    }
                }
                if let alias, alias.unaligned {
                    // The app's callout, in amber: its mail may be treated as spam.
                    NoticeRow(
                        icon: .alert, iconColor: .accentAmber,
                        text: Text("Gmail sends this address from its own servers, so some recipients may treat it as spam. In Gmail, send it through its own SMTP server, or add Gmail to \(Self.domain(of: alias.address))’s SPF and DKIM."),
                        divider: true
                    )
                }
                if !replyTo.isEmpty {
                    ListRow(Text("Replies go to"), divider: gmail) { ListRowValue(Text(verbatim: replyTo)) }
                }
                if alias?.gmailDefault == true {
                    ListRow(Text("New messages")) { ListRowValue(Text("Start from it")) }
                }
                if gmail {
                    Button { openURL(AddressesView.gmailSendAs(account)) } label: {
                        ListRow(Text("Open Gmail settings"), icon: .settings, titleColor: .accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Signature

    @ViewBuilder
    private func signature(_ account: Account, alias: Account.Alias?) -> some View {
        let signatures = app.signatures[account.id] ?? []
        let offersGmail = account.kind == .gmail && (alias?.gmailSignature ?? account.gmailSignature)
        SectionHeader("SIGNATURE")
        GroupCard {
            if alias != nil {
                option(Text("Account default"), .accountDefault, value: signatures.first(where: \.isDefault)?.displayName, first: true)
            }
            option(Text("No signature"), .none, first: alias == nil)
            ForEach(signatures, id: \.id) { signature in
                option(signature.displayName, .signature(signature.id))
            }
            if offersGmail {
                Button {
                    Task {
                        await app.importGmailSignature(for: address, in: account.id)
                        if let account = app.account(accountID) { choice = await app.addressSignature(address, in: account) }
                    }
                } label: {
                    ListRow(Text("Use Gmail’s signature"), icon: .plus, titleColor: .accent)
                }
                .buttonStyle(.plain)
            }
        }
        GroupFootnote(alias == nil
            ? Text("New messages, replies and forwards from this address start with the account’s default signature.")
            : offersGmail
            ? Text("Messages from this address start with this signature. Use Gmail’s signature adds the one Gmail keeps for it to this account’s signatures.")
            : Text("Messages from this address start with this signature."))
    }

    /// A choice of signature, checked when it is the one its mail starts with.
    private func option(_ title: Text, _ option: AddressSignature, value shown: Text? = nil, first: Bool = false) -> some View {
        let chosen = choice == option
        return Button {
            guard let account = app.account(accountID), !chosen else { return }
            let before = choice
            choice = option
            Task {
                if await !app.setAddressSignature(option, for: address, in: account) { choice = before }
            }
        } label: {
            ListRow(title, divider: !first) {
                if let shown { ListRowValue(shown) }
                if chosen { Icon(.check, size: 18).foregroundStyle(Color.accent) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Helpers

    private static func domain(of address: String) -> String {
        address.split(separator: "@").last.map(String.init) ?? address
    }
}

#Preview {
    NavigationStack { AddressView(accountID: SampleData.work.id, address: "luan@gjokaj.dev") }
        .environment(AppModel.sample())
}
