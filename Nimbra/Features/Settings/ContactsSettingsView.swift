import Contacts
import NimbraCore
import SwiftUI

/// 08 · Settings · Contacts: Apple Contacts first, then each account's own contacts, one
/// row per account, connected or offering to connect, with the switch and where they stand.
/// They fill in names in suggestions, People in Search and senders' pictures. Pull to
/// refresh syncs them now. What iOS allows is read again as the screen opens and when the
/// app is back from iOS Settings.
struct ContactsSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsScreen(title: Text("Contacts")) {
            GroupCard {
                AppleContactsSettingsRow(row: appleRow)
            }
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
            }
            GroupFootnote("Names and photos from your contacts show in suggestions, search and mail. They stay on this iPhone, encrypted.")
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await app.syncEveryContacts() }
        .onAppear { app.systemContacts.refreshAccess() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { app.systemContacts.refreshAccess() }
        }
        .task {
            await app.systemContacts.loadKept()
            await app.loadContactsStatuses()
        }
    }

    private var appleRow: AppleContactsRow {
        let contacts = app.systemContacts
        return AppleContactsRow(access: contacts.access, isOn: contacts.isOn, kept: contacts.kept, isSyncing: contacts.isSyncing)
    }

    private func sharesAddress(_ account: Account) -> Bool {
        app.accounts.contains { $0.id != account.id && $0.email.caseInsensitiveCompare(account.email) == .orderedSame }
    }
}

#Preview("Apple Contacts not connected") {
    ContactsSettingsView.preview(.synced, apple: .notDetermined)
}

#Preview("Apple Contacts limited") {
    ContactsSettingsView.preview(.synced, apple: .limited)
}

#Preview("Apple Contacts off") {
    ContactsSettingsView.preview(.synced, appleOn: false)
}

#Preview("Apple Contacts denied") {
    ContactsSettingsView.preview(.synced, apple: .denied)
}

#Preview("Apple Contacts restricted") {
    ContactsSettingsView.preview(.synced, apple: .restricted)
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
