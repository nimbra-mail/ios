import Foundation

/// The accounts to sign in to again, where their mail would be: a mailbox that has nothing to
/// show until then lists them (`SignInList`), and one that has other mail says so above it
/// (`SignedOutLine`).
extension AppModel {
    /// The accounts of a listing that are signed out.
    func signedOutAccounts(in key: ListingKey?) -> [Account] {
        accounts(of: key).filter { signedOut.contains($0.id) }
    }

    /// The accounts to list in the place of a mailbox's mail: none while it has something to
    /// show, or one of its accounts can still bring it. An account's own mailbox names that
    /// account first, then the others of its Space that are signed out too.
    func accountsToSignIn(for key: ListingKey?) -> [Account] {
        guard let key else { return [] }
        let own = accounts(of: key)
        guard !own.isEmpty, own.allSatisfy({ signedOut.contains($0.id) }) else { return [] }
        if let listing = listings[key], !listing.threads.isEmpty || listing.isListed { return [] }
        return own + spaceAccounts.filter { account in signedOut.contains(account.id) && !own.contains { $0.id == account.id } }
    }

    /// The accounts the Inbox lists in its mail's place: once the first is signed in to, the
    /// list stays for the others (`reconnecting`).
    var inboxAccountsToSignIn: [Account] {
        let kept = reconnecting.compactMap { id in accounts.first { $0.id == id } }
        if kept.contains(where: { signedOut.contains($0.id) }) { return kept }
        return accountsToSignIn(for: inboxKey)
    }

    /// The Inbox has an account signed in to, so it can be opened without the others.
    var canOpenInbox: Bool { !reconnecting.isEmpty && accountsToSignIn(for: inboxKey).isEmpty }

    private func accounts(of key: ListingKey?) -> [Account] {
        guard let key else { return [] }
        return key.isEveryAccount ? spaceAccounts : accounts.filter { $0.id == key.account }
    }
}
