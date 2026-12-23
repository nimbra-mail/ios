import Foundation
import NimbraCore

nonisolated extension ListingKey {
    /// Every account's `mailbox` merged, newest first (All inboxes is the inbox's). No
    /// account has an empty id, so the key never names one; actions on its rows reach it
    /// like any listing.
    static func every(_ mailbox: Mailbox) -> ListingKey {
        ListingKey(account: "", mailbox: mailbox)
    }

    /// All inboxes: every account's inbox merged, newest first.
    static let allInboxes = every(.inbox)

    /// A list of every account's mailbox (All inboxes, or Starred, Sent… of every account).
    var isEveryAccount: Bool { account.isEmpty }
}

/// All inboxes (11 · All inboxes) and every account's other mailboxes (06 · Mailboxes ·
/// Every account): what the device keeps of each account's mailbox at once, then each
/// account's newest threads fetched side by side, a page more as the list is scrolled.
extension AppModel {
    /// One page of each account's mailbox.
    static let allInboxesPage: UInt32 = 30

    /// The mailboxes Mailboxes lists for every account at once, as the Mac's sidebar does
    /// under All inboxes.
    static let everyAccountMailboxes: [Mailbox] = [.starred, .important, .snoozed, .reminders, .drafts, .sent, .spam, .trash]

    var allInboxesListing: Listing? { listings[.allInboxes] }

    /// Unread threads in every inbox (of the Space shown).
    var allInboxesUnread: Int {
        spaceAccounts.reduce(0) { $0 + inboxUnread($1.id) }
    }

    /// What an every-account mailbox's row counts: each account's count added up.
    func everyCount(_ mailbox: Mailbox) -> Int {
        spaceAccounts.reduce(0) { $0 + count(mailbox, in: $1.id) }
    }

    /// The every-account mailboxes Mailboxes lists: Important only while some account has
    /// it (Gmail's own).
    var everyAccountMailboxes: [Mailbox] {
        let hasImportant = spaceAccounts.contains { $0.kind == .gmail }
        return Self.everyAccountMailboxes.filter { $0 != .important || hasImportant }
    }

    /// The account with this id, turned off or not: the one a row of All inboxes is from, for
    /// its tag, or the one a Settings page is about.
    func account(_ id: Account.ID) -> Account? {
        allAccounts.first { $0.id == id }
    }

    /// All inboxes, from the device at once, then up to date.
    func showAllInboxes() async {
        await showEvery(.inbox)
    }

    /// Every account's `mailbox`, from the device at once, then up to date.
    func showEvery(_ mailbox: Mailbox) async {
        await loadCachedEvery(mailbox)
        if mailbox == .snoozed || mailbox == .reminders {
            for account in spaceAccounts { await loadSnoozes(account.id) }
        }
        await refreshEvery(mailbox)
    }

    func refreshAllInboxes() async {
        await refreshEvery(.inbox)
    }

    /// Every account's newest threads of `mailbox`, as far as the list was scrolled. An
    /// account that cannot be reached is left out; all of them failing is the error.
    /// Network.
    func refreshEvery(_ mailbox: Mailbox) async {
        let key = ListingKey.every(mailbox)
        await loadCachedEvery(mailbox)
        guard listings[key]?.isRefreshing != true else { return }
        // MARK: Spaces: started for the Space shown; another shown by the time it lands, it
        // keeps nothing (rows, unread, first syncs), nor touches that Space's list.
        let generation = spaceGeneration
        listings[key, default: Listing()].isRefreshing = true
        defer { if generation == spaceGeneration { listings[key]?.isRefreshing = false } }
        let perAccount = everyPerAccount[mailbox] ?? Self.allInboxesPage
        guard let page = await engine(work: {
            try mailbox == .inbox ? $0.allInboxes(perAccount: perAccount) : $0.everyMailbox(mailbox: mailbox, perAccount: perAccount)
        }), generation == spaceGeneration else { return }
        if page.failedAccounts == 0 { isOffline = false }
        // MARK: First sync
        if mailbox == .inbox { finishFirstSyncs(page) }
        let names = labelNamesByAccount
        var listing = listings[key] ?? Listing()
        // An account that could not be reached is missing from the page, so only a whole
        // page says what left is gone.
        listing.threads = keepingOutLeft(page.threads.map { Self.thread($0, names: names) }, in: key, fresh: page.failedAccounts == 0)
        // A full page from some account means it may have more.
        let byAccount = Dictionary(grouping: page.threads, by: { $0.accountId ?? "" })
        listing.nextPage = byAccount.values.contains { $0.count >= Int(perAccount) } ? String(perAccount) : nil
        listing.isFresh = true
        listings[key] = listing
        askAttachmentFlags(key)
        // `labelId` is the account here: each account's count of the mailbox.
        if mailbox == .inbox {
            for count in page.unread {
                unread[count.labelId, default: [:]]["INBOX"] = Int(count.unread)
            }
        }
    }

    /// Every account's `mailbox` as kept on the device, when nothing lists it yet. All
    /// inboxes is kept as it was when the device has listed every account's inbox, so an
    /// empty one is Inbox zero before the network answers. Disk.
    private func loadCachedEvery(_ mailbox: Mailbox) async {
        let key = ListingKey.every(mailbox)
        guard listings[key] == nil else { return }
        let names = labelNamesByAccount
        // MARK: Spaces: kept only while the Space it was read for is still shown.
        let generation = spaceGeneration
        // All inboxes is the engine's every inbox; its own call says so.
        guard let rows = await engine(work: { try mailbox == .inbox ? $0.cachedAllInboxes() : $0.cachedEveryMailbox(mailbox: mailbox) }),
              generation == spaceGeneration, listings[key] == nil else { return }
        var listing = Listing(threads: keepingOutLeft(rows.map { Self.thread($0, names: names) }, in: key, fresh: false))
        let listed = spaceAccounts
        listing.isKept = mailbox == .inbox && !listed.isEmpty && listed.allSatisfy { firstSyncStore.hasLoaded($0.id) }
        listings[key] = listing
        askAttachmentFlags(key)
    }

    func loadMoreAllInboxes() async {
        await loadMoreEvery(.inbox)
    }

    /// The next page of every account's `mailbox`. Network.
    func loadMoreEvery(_ mailbox: Mailbox) async {
        let key = ListingKey.every(mailbox)
        guard let listing = listings[key], listing.nextPage != nil, !listing.isLoadingMore else { return }
        listings[key]?.isLoadingMore = true
        defer { listings[key]?.isLoadingMore = false }
        everyPerAccount[mailbox, default: Self.allInboxesPage] += Self.allInboxesPage
        await refreshEvery(mailbox)
    }

    /// Each account's label names, by account.
    private var labelNamesByAccount: [Account.ID: [String: String]] {
        Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, labelNames($0.id)) })
    }

    /// A merged row, in its own account, with that account's label names.
    private static func thread(_ row: NimbraCore.ThreadRow, names: [Account.ID: [String: String]]) -> MailThread {
        let account = row.accountId ?? ""
        return MailThread(row: row, account: account, labelNames: names[account] ?? [:])
    }
}
