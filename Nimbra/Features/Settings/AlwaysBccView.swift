import SwiftUI

/// Settings › an account › Always Bcc: the addresses that get a copy of everything the
/// account sends. Composing shows them in Bcc, where one can be removed for that message.
struct AlwaysBccView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app

    var body: some View {
        if let account = app.account(accountID) {
            SettingsScreen(title: Text("Always Bcc")) {
                AddressListEditor(
                    addresses: account.alwaysBcc, placeholder: "archive@example.com",
                    footnote: Text("Every message this account sends, replies and forwards too, goes to these addresses as Bcc. Separate them with commas. Remove one from a message in its Bcc."),
                    removeName: "Remove address"
                ) { typed in
                    await app.addAlwaysBcc(typed, to: accountID)
                } remove: { address in
                    await app.removeAlwaysBcc(address, from: accountID)
                }
            }
        }
    }
}

#Preview {
    NavigationStack { AlwaysBccView(accountID: SampleData.work.id) }
        .environment(AppModel.sample())
}
