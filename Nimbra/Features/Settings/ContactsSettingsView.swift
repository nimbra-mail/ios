import NimbraCore
import SwiftUI

/// 08 · Settings · Contacts: each account's own contacts, one row per account, connected
/// or offering to connect, with the switch and where they stand. They fill in names in
/// suggestions, People in Search and senders' pictures. Pull to refresh syncs them now.
struct ContactsSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsScreen(title: Text("Contacts")) {
            // Shown once their statuses are read (Settings reads them as it opens).
            let listed = app.accounts.filter { app.contactsStatuses[$0.id] != nil }
            if !listed.isEmpty {
                SectionHeader("ACCOUNTS")
                GroupCard {
                    ForEach(Array(listed.enumerated()), id: \.element.id) { index, account in
                        if let row = app.contactsRow(account) {
                            ContactsAccountRow(account: account, row: row, showsKind: sharesAddress(account), divider: index > 0)
                        }
                    }
                }
                GroupFootnote("Names and photos from your contacts show in suggestions, search and mail. They stay on this iPhone, encrypted.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await app.syncAllContacts(force: true) }
        .task { await app.loadContactsStatuses() }
    }

    private func sharesAddress(_ account: Account) -> Bool {
        app.accounts.contains { $0.id != account.id && $0.email.caseInsensitiveCompare(account.email) == .orderedSame }
    }
}

#Preview("Needs an app password") {
    ContactsSettingsView.preview(.needsAppPassword)
}

#Preview("Synced") {
    ContactsSettingsView.preview(.synced)
}

#Preview("Off") {
    ContactsSettingsView.preview(.off)
}

#Preview("Waiting") {
    ContactsSettingsView.preview(.waiting)
}

#Preview("Syncing") {
    ContactsSettingsView.preview(.syncing(done: 48))
}

#Preview("Needs permission") {
    ContactsSettingsView.preview(.needsPermission)
}

#Preview("Not available") {
    ContactsSettingsView.preview(.notAvailable)
}

#Preview("Failed") {
    ContactsSettingsView.preview(.failed(message: "The contacts server didn’t answer. Try again later.", retryAtMs: 0))
}

#Preview("Rate limited") {
    ContactsSettingsView.preview(.rateLimited(untilMs: Int64(Date.now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)))
}

#Preview("Not signed in") {
    ContactsSettingsView.preview(.signedOut)
}
