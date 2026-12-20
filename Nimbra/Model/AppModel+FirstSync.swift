import Foundation
import NimbraCore

/// What the first-sync card names: the account's service, or its mail when the account
/// has no service name (IMAP, JMAP) or several accounts are shown at once, as the Mac's
/// `first_sync_pill` decides.
nonisolated enum FirstSyncService: Equatable, Sendable {
    case gmail
    case outlook
    case mail

    init(_ kind: Account.Kind) {
        switch kind {
        case .gmail: self = .gmail
        case .microsoft: self = .outlook
        case .imap, .jmap: self = .mail
        }
    }

    /// The card's line ("Loading Gmail for the first time…").
    var line: String {
        switch self {
        case .gmail: Self.loading(service: "Gmail")
        case .outlook: Self.loading(service: "Outlook")
        case .mail: String(localized: "Loading your mail for the first time…", comment: "First sync card: an account's mail coming down for the first time, while the inbox has nothing yet (IMAP, JMAP, or every account at once).")
        }
    }

    /// The service's name is a brand, the same in every language.
    private static func loading(service: String) -> String {
        String(localized: "Loading \(service) for the first time…", comment: "First sync card: an account's mail coming down for the first time, while the inbox has nothing yet. The argument is the service: Gmail or Outlook.")
    }
}

/// An account's first sync: its inbox has nothing kept on this device and the device has
/// never finished a listing of it. The inbox keeps its loading rows, and a card above the
/// tab bar says the mail is coming down for the first time, until that listing ends.
extension AppModel {
    /// Before an account's inbox is refreshed: whether it is loading for the first time.
    /// An account with rows kept already counts as loaded, so nobody who already uses the
    /// app sees the card. Disk, once per account until it has loaded.
    func checkFirstSync(_ account: Account.ID) async {
        guard !firstSyncStore.hasLoaded(account), !firstSyncing.contains(account) else { return }
        guard let rows = await engine(for: account, work: { try $0.cachedThreads(accountId: account, mailbox: .inbox) }) else { return }
        if rows.isEmpty {
            firstSyncing.insert(account)
        } else {
            firstSyncStore.markLoaded(account)
        }
    }

    /// The inbox's refresh ended: listed (`loaded`), or failed, which shows as any failure
    /// does; the next refresh that succeeds marks it loaded.
    func finishFirstSync(_ account: Account.ID, loaded: Bool) {
        if loaded { firstSyncStore.markLoaded(account) }
        firstSyncing.remove(account)
    }

    /// All inboxes came back: each account it listed has loaded (every one of the Space
    /// shown, when none failed), and any first sync still showing ends.
    func finishFirstSyncs(_ page: AllInboxesPage) {
        let listed = page.failedAccounts == 0 ? Set(spaceAccounts.map(\.id)) : Set(page.threads.compactMap(\.accountId))
        for account in listed { firstSyncStore.markLoaded(account) }
        firstSyncing.removeAll()
    }

    /// What the card says over a listing: for an account's own, while that account syncs
    /// for the first time; for every account's, while any of them does.
    func firstSync(for key: ListingKey?) -> FirstSyncService? {
        guard let key, !firstSyncing.isEmpty else { return nil }
        if key.isEveryAccount {
            return spaceAccounts.contains { firstSyncing.contains($0.id) } ? .mail : nil
        }
        guard firstSyncing.contains(key.account), let account = account(key.account) else { return nil }
        return FirstSyncService(account.kind)
    }

    /// The account is gone: so is what the device knew about its first sync.
    func forgetFirstSync(_ account: Account.ID) {
        firstSyncing.remove(account)
        firstSyncStore.forget(account)
    }
}
