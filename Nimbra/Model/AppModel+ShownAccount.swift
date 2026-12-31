import Foundation

/// The one choice of an account on the iPhone: the bar's round button, the Inbox and
/// Mailboxes all show the same one, or every account of the Space shown.
extension AppModel {
    /// What there is to show one after the other: every account together (nil), then each of
    /// the Space shown; its one account alone when it has no other.
    var accountStops: [Account.ID?] {
        let ids = spaceAccounts.map(\.id)
        return ids.count > 1 ? [nil] + ids : ids
    }

    /// Which of `accountStops` is shown.
    var accountStop: Int {
        isInboxMerged ? 0 : accountStops.firstIndex(of: accountID) ?? 0
    }

    /// Shows an account's mail, or (nil) every account's, in the Inbox and in Mailboxes.
    func showAccount(_ id: Account.ID?) {
        guard let id else {
            guard spaceAccounts.count > 1 else { return }
            reconnecting = []
            showsEveryAccount = true
            return
        }
        guard spaceAccounts.contains(where: { $0.id == id }) else { return }
        // Picked while the list of accounts to sign in to is up, the one shown too: its mail.
        reconnecting = []
        let changes = id != accountID
        accountID = id
        if showsEveryAccount {
            // Lists the inbox itself.
            showsEveryAccount = false
        } else if changes {
            Task { await showInbox() }
        }
    }

    /// What an account is called where only its name shows: its address when another of the
    /// Space has the same name (two addresses at one provider).
    func distinctName(_ account: Account) -> String {
        spaceAccounts.contains { $0.id != account.id && $0.name == account.name } ? account.email : account.name
    }
}
