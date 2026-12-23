import Foundation
import NimbraCore

/// Mailboxes and the inbox: what the device keeps comes first, at once and offline, then
/// the server's changes (`refresh`), then more pages as the list is scrolled (`loadMore`).
extension AppModel {
    /// Whether the account has the split inbox (Gmail's categories), as the engine lists
    /// its mailboxes. Accounts with their own servers have one inbox.
    func hasSplitInbox(_ account: Account.ID?) -> Bool {
        guard let account else { return false }
        return mailboxes[account]?.contains { $0.section == .split } ?? false
    }

    /// The Inbox tab lists every account's inbox merged: the iPhone's, with more than one
    /// account (in the Space shown).
    var isInboxMerged: Bool {
        inboxMergesAccounts && spaceAccounts.count > 1
    }

    /// Whether the Inbox tab has the split inbox's chips: the account's, or merged, any
    /// account's (a category then lists every Gmail account's).
    var inboxHasSplit: Bool {
        isInboxMerged ? spaceAccounts.contains { hasSplitInbox($0.id) } : hasSplitInbox(accountID)
    }

    /// The mailbox the Inbox tab lists: the category picked, or the whole inbox.
    var inboxMailbox: Mailbox {
        inboxHasSplit ? split?.mailbox ?? .inbox : .inbox
    }

    /// The Inbox tab's listing: every account's (merged), else the account's; none in an
    /// empty Space.
    var inboxKey: ListingKey? {
        if isInEmptySpace { return nil }
        if isInboxMerged { return .every(inboxMailbox) }
        return accountID.map { ListingKey(account: $0, mailbox: inboxMailbox) }
    }

    /// The inbox's threads, newest first.
    var inboxThreads: [MailThread] {
        inboxKey.flatMap { listings[$0]?.threads } ?? []
    }

    var inboxListing: Listing? {
        inboxKey.flatMap { listings[$0] }
    }

    /// Unread threads in a split inbox category of the account shown, or (nil) in its
    /// whole inbox.
    /// Merged, every account's together.
    func unreadCount(_ category: SplitCategory?) -> Int {
        let mailbox = category?.mailbox ?? .inbox
        if isInboxMerged { return spaceAccounts.reduce(0) { $0 + count(mailbox, in: $1.id) } }
        return accountID.map { count(mailbox, in: $0) } ?? 0
    }

    /// Unread threads in an account's inbox.
    func inboxUnread(_ account: Account.ID) -> Int {
        unread[account]?["INBOX"] ?? 0
    }

    /// Snoozed threads and reminders of the account shown.
    var snoozed: [MailThread] {
        accountID.flatMap { snoozedThreads[$0] } ?? []
    }

    /// Shows a split inbox category, or (nil) the whole inbox.
    func selectSplit(_ category: SplitCategory?) async {
        guard category != split else { return }
        split = category
        await showInbox()
    }

    /// The inbox of the account shown (merged, every account's): from the device, then
    /// up to date.
    func showInbox() async {
        guard let key = inboxKey else { return }
        lastShown = key
        if key.isEveryAccount {
            await showEvery(key.mailbox)
            for account in spaceAccounts { await loadSnoozed(account.id) }
        } else {
            await show(key)
            await loadSnoozed(key.account)
        }
    }

    /// Refreshes the inbox shown and says how many threads came into it (pull to refresh).
    func refreshInboxCountingNew() async -> Int {
        let before = Set(inboxThreads.map(\.id))
        await refreshInbox()
        return inboxThreads.count { !before.contains($0.id) }
    }

    /// The Inbox tab's listing up to date (pull to refresh). Network.
    func refreshInbox() async {
        if let key = inboxKey { await refreshListing(key) }
    }

    /// A mailbox: what the device keeps at once, then brought up to date.
    func show(_ key: ListingKey) async {
        await refresh(key)
    }

    /// A mailbox as kept on the device. An inbox the device has listed before is kept as
    /// it was, so an empty one is Inbox zero before the network answers. Disk.
    func loadCached(_ key: ListingKey) async {
        let names = labelNames(key.account)
        // Only while nothing lists it yet: a second reader, or a refresh, came first.
        guard let rows = await engine(for: key.account, work: { try $0.cachedThreads(accountId: key.account, mailbox: key.mailbox) }),
              listings[key] == nil else { return }
        var listing = Listing()
        let threads = rows.map { MailThread(row: $0, account: key.account, labelNames: names) }
        listing.threads = keepingOutLeft(threads, in: key, fresh: false)
        if key.mailbox == .inbox, firstSyncStore.hasLoaded(key.account) { listing.isKept = true }
        listings[key] = listing
        askAttachmentFlags(key)
    }

    /// Brings a mailbox up to date with the server and lists it from the device again,
    /// with the account's counts and labels. Network.
    func refresh(_ key: ListingKey) async {
        // What the device keeps first, whichever asks first (the launch's inbox, or the
        // refresh of every account beside it), so nothing waits on the network for it.
        if listings[key] == nil { await loadCached(key) }
        guard listings[key]?.isRefreshing != true else { return }
        listings[key, default: Listing()].isRefreshing = true
        defer { listings[key]?.isRefreshing = false }
        let started = clock.now()
        // MARK: First sync
        let isInbox = key.mailbox == .inbox
        if isInbox { await checkFirstSync(key.account) }

        let labelIDs = countedLabels(key.account)
        let fetched = await engine(for: key.account) { engine -> (ThreadPage, [NimbraCore.ThreadRow], [MailboxEntry], [LabelCount]) in
            let page: ThreadPage
            do {
                page = try engine.refreshMailbox(accountId: key.account, mailbox: key.mailbox)
            } catch NimbraError.HistoryExpired {
                // The change feed was too old: the engine lists it afresh on the next try.
                page = try engine.refreshMailbox(accountId: key.account, mailbox: key.mailbox)
            }
            let rows = try engine.cachedThreads(accountId: key.account, mailbox: key.mailbox)
            let boxes = try engine.mailboxes(accountId: key.account)
            // The server's counts; what was kept when they cannot be fetched.
            let counts = try (try? engine.counts(accountId: key.account, labelIds: labelIDs))
                ?? engine.cachedCounts(accountId: key.account)
            return (page, rows, boxes, counts)
        }
        if isInbox { finishFirstSync(key.account, loaded: fetched != nil) }
        guard let (page, rows, boxes, counts) = fetched else { return }
        reached(key.account)
        if key.mailbox == .inbox {
            inboxCurrentSince[key.account] = started
            // A mail check got through: the Sent copies an IMAP account kept go in now.
            fileSentCopies(afterCheckOf: key.account)
        }
        mailboxes[key.account] = boxes
        setCounts(counts, for: key.account)
        let names = labelNames(key.account)
        var listing = listings[key] ?? Listing()
        let threads = rows.map { MailThread(row: $0, account: key.account, labelNames: names) }
        listing.threads = keepingOutLeft(threads, in: key, fresh: true)
        if !listing.isFresh || listing.nextPage == nil { listing.nextPage = page.nextPage }
        listing.isFresh = true
        listings[key] = listing
        askAttachmentFlags(key)
    }

    /// The next page of a mailbox, kept after what is listed. Network.
    func loadMore(_ key: ListingKey) async {
        guard let listing = listings[key], let page = listing.nextPage, !listing.isLoadingMore else { return }
        listings[key]?.isLoadingMore = true
        defer { listings[key]?.isLoadingMore = false }
        guard let more = await engine(for: key.account, work: { try $0.loadMore(accountId: key.account, mailbox: key.mailbox, page: page) }) else { return }
        reached(key.account)
        let names = labelNames(key.account)
        var threads = listings[key]?.threads ?? []
        let known = Set(threads.map(\.id))
        let added = more.threads.map { MailThread(row: $0, account: key.account, labelNames: names) }.filter { !known.contains($0.id) }
        threads += keepingOutLeft(added, in: key, fresh: false)
        listings[key]?.threads = threads
        listings[key]?.nextPage = more.nextPage
        askAttachmentFlags(key)
    }

    /// The inbox's next page.
    func loadMoreInbox() async {
        guard let key = inboxKey else { return }
        await loadMoreListing(key)
    }

    /// An account's mailboxes as last fetched. Disk.
    func loadMailboxes(_ account: Account.ID) async {
        if let boxes = await engine(for: account, work: { try $0.mailboxes(accountId: account) }) {
            mailboxes[account] = boxes
        }
    }

    /// An account's counts as last fetched. Disk.
    func loadCachedCounts(_ account: Account.ID) async {
        if let counts = await engine(for: account, work: { try $0.cachedCounts(accountId: account) }) {
            setCounts(counts, for: account)
        }
    }

    /// The account's snoozed threads and reminders. Disk.
    func loadSnoozed(_ account: Account.ID) async {
        guard let list = await engine(for: account, work: { try $0.snoozed(accountId: account) }) else { return }
        snoozedThreads[account] = list.map { snoozed in
            MailThread(
                id: .init(account: snoozed.accountId ?? account, thread: snoozed.threadId),
                subject: snoozed.subject,
                sender: Person(name: snoozed.sender, email: ""),
                snippet: snoozed.snippet,
                date: Date(milliseconds: snoozed.untilMs),
                messageCount: 1,
                snoozedUntil: Date(milliseconds: snoozed.untilMs)
            )
        }
    }

    // MARK: Helpers

    /// The labels whose counts the app shows: the inbox, the split inbox, and every one of
    /// the account's labels and of its shared mailboxes' folders, as the Mac counts them
    /// (Gmail's engine asks about only its first few, each count being a request of its own).
    private func countedLabels(_ account: Account.ID) -> [String] {
        var ids = ["INBOX"]
        // Mailboxes: Important's and Spam's unread and Drafts' total, as 06 · Mailboxes
        // shows them.
        if hasSplitInbox(account) {
            ids += SplitCategory.allCases.flatMap(\.labelIDs)
            ids.append("IMPORTANT")
        }
        ids += ["DRAFT", "SPAM"]
        for entry in mailboxes[account] ?? [] {
            if case .label(let id) = entry.mailbox { ids.append(id) }
        }
        for folder in sharedFolders[account] ?? [] { ids.append(folder.id) }
        return ids
    }

    /// The account's labels' names, by id.
    func labelNames(_ account: Account.ID) -> [String: String] {
        var names: [String: String] = [:]
        for entry in mailboxes[account] ?? [] {
            if case .label(let id) = entry.mailbox, let name = entry.name { names[id] = name }
        }
        return names
    }

    private func setCounts(_ counts: [LabelCount], for account: Account.ID) {
        var byLabel = unread[account] ?? [:]
        var total = totals[account] ?? [:]
        for count in counts {
            byLabel[count.labelId] = Int(count.unread)
            total[count.labelId] = Int(count.total)
        }
        unread[account] = byLabel
        totals[account] = total
    }
}
