import SwiftUI

/// Settings › an account › Shared mailboxes: the Microsoft 365 mailboxes opened with the
/// account's own sign-in. Microsoft is asked before one is added; what it refuses shows
/// under the field.
struct SharedMailboxesView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app

    var body: some View {
        if let account = app.account(accountID) {
            SettingsScreen(title: Text("Shared mailboxes")) {
                AddressListEditor(
                    addresses: account.sharedMailboxes, placeholder: "support@example.com",
                    footnote: Text("Mailboxes you have Full Access to in Microsoft 365, such as support@."),
                    addingTitle: "Checking…", removeName: "Remove shared mailbox"
                ) { typed in
                    await app.addSharedMailbox(typed, to: accountID)
                } remove: { address in
                    await app.removeSharedMailbox(address, from: accountID)
                }
            }
        }
    }
}

#Preview {
    NavigationStack { SharedMailboxesView(accountID: SampleData.work.id) }
        .environment(AppModel.sample())
}
