import Foundation
import NimbraCore

/// Whether an id is one message's row's, not a conversation's: how the engine itself tells
/// them apart. Nothing else is ever read out of an id.
nonisolated func isMessageRow(_ id: String) -> Bool { id.hasPrefix("m:") }

nonisolated extension MailThread.ID {
    /// This is one message of a conversation, listed on its own (`isMessageRow`).
    var isMessage: Bool { isMessageRow(thread) }
}

nonisolated extension MailEngine {
    /// What a row opens: its one message, always from the server, or its conversation, as
    /// kept on the device, else from the server. Never the conversation in a message's place.
    func thread(of id: MailThread.ID) throws -> NimbraCore.MailThread {
        if id.isMessage { return try readMessage(accountId: id.account, rowId: id.thread) }
        return try cachedThread(accountId: id.account, threadId: id.thread)
            ?? readThread(accountId: id.account, threadId: id.thread)
    }

    /// A mailbox's conversations up to date. Network.
    func refreshKept(_ key: ListingKey) throws -> ThreadPage {
        do {
            return try refreshMailbox(accountId: key.account, mailbox: key.mailbox)
        } catch NimbraError.HistoryExpired {
            // The change feed was too old: the engine lists it afresh on the next try.
            return try refreshMailbox(accountId: key.account, mailbox: key.mailbox)
        }
    }

    /// The server's counts; what was kept when they cannot be fetched.
    func countsNow(_ account: String, _ labels: [String]) throws -> [LabelCount] {
        try (try? counts(accountId: account, labelIds: labels)) ?? cachedCounts(accountId: account)
    }
}

/// One row per message (Settings › Lists and swipes › Group messages into conversations, off), as
/// on the Mac. A row is then one email, with an id of its own that the engine takes wherever
/// a thread's goes: reading, answering, Done, Trash, labels and read are that email's alone;
/// Snooze and Remind me are its conversation's. The engine keeps none of these lists on the
/// device: they are fetched as they open, and offline there is only what this run listed.
extension AppModel {
    /// Messages asked for at once, and the most the engine gives in one page.
    nonisolated static let messagesPage = 30
    nonisolated static let mostMessages = 100
    /// Pages with no row in them followed in a row before the list is left as it is.
    nonisolated private static let emptyPages = 20
    /// An every-account list of messages has more: where each account's starts is in
    /// `everyMessagesNext`.
    nonisolated private static let moreMessages = "more"

    /// Whether `mailbox` lists one row per message. Snoozed and Reminders list what was put
    /// away, which is conversations, and Drafts opens what is being written by its conversation.
    func listsMessages(_ mailbox: Mailbox) -> Bool {
        !preferences.conversations && mailbox != .snoozed && mailbox != .reminders && mailbox != .drafts
    }

    /// How many messages a refresh asks for: as many as are listed, in whole pages, within
    /// what one page holds.
    nonisolated static func messagesAsked(listed: Int) -> UInt32 {
        let whole = (listed + messagesPage - 1) / messagesPage * messagesPage
        return UInt32(min(max(whole, messagesPage), mostMessages))
    }

    /// What stays of `listed` under `fresh`, the newest rows of the same list, just fetched:
    /// the rows past the last of them, so a refresh never shortens a list someone scrolled.
    /// Nothing when the fetch brought the `whole` list, nor when the two do not meet: what
    /// came between them is not known.
    nonisolated static func olderThan(_ fresh: [MailThread], listed: [MailThread], whole: Bool) -> [MailThread] {
        guard !whole, let oldest = fresh.map(\.date).min() else { return [] }
        let ids = Set(fresh.map(\.id))
        guard listed.contains(where: { ids.contains($0.id) }) else { return [] }
        return listed.filter { !ids.contains($0.id) && $0.date <= oldest }
    }

    // MARK: An account's

    /// An account's messages in `mailbox` from `page` on. A page can come back short, or
    /// empty with more behind it, so empty ones are passed over. Nil when it failed. Network.
    private func messages(_ key: ListingKey, from page: String?, limit: UInt32) async -> (rows: [MailThread], next: String?)? {
        var next = page
        for _ in 0..<Self.emptyPages {
            let from = next
            let got = await engine(for: key.account) {
                try $0.messagesPage(accountId: key.account, mailbox: key.mailbox, page: from, limit: limit)
            }
            guard let got else { return nil }
            reached(key.account)
            if !got.threads.isEmpty || got.nextPage == nil {
                let names = labelNames(key.account)
                return (got.threads.map { MailThread(row: $0, account: key.account, labelNames: names) }, got.nextPage)
            }
            next = got.nextPage
        }
        return ([], next)
    }

    /// Brings an account's list of messages up to date. `again`: from the start, keeping no
    /// row past what comes (after a change that took more than one row). Network.
    func refreshMessages(_ key: ListingKey, again: Bool = false) async {
        guard listings[key]?.isRefreshing != true else { return }
        let generation = rowsGeneration
        listings[key, default: Listing()].isRefreshing = true
        defer { if generation == rowsGeneration { listings[key]?.isRefreshing = false } }
        let since = startListing()
        let page = await messages(key, from: nil, limit: Self.messagesAsked(listed: listings[key]?.threads.count ?? 0))
        guard generation == rowsGeneration, var listing = listings[key] else { return }
        guard let page else {
            listings[key]?.isUnavailable = listing.threads.isEmpty && !listing.isFresh
            return
        }
        let whole = page.next == nil
        let older = again ? [] : Self.olderThan(page.rows, listed: listing.threads, whole: whole)
        listing.threads = keepingOutLeft(page.rows, in: key, fresh: whole, since: since) + older
        if older.isEmpty { listing.nextPage = page.next }
        listing.isFresh = true
        listing.isUnavailable = false
        listings[key] = listing
        askAttachmentFlags(key)
    }

    /// The next page of an account's messages, after what is listed. Network.
    func loadMoreMessages(_ key: ListingKey) async {
        guard let listing = listings[key], let next = listing.nextPage, !listing.isLoadingMore else { return }
        let generation = rowsGeneration
        listings[key]?.isLoadingMore = true
        defer { if generation == rowsGeneration { listings[key]?.isLoadingMore = false } }
        let since = startListing()
        guard let page = await messages(key, from: next, limit: UInt32(Self.messagesPage)), generation == rowsGeneration,
              // Listed afresh meanwhile: this page is no longer the one after what is listed.
              listings[key]?.nextPage == next else { return }
        let listed = Set((listings[key]?.threads ?? []).map(\.id))
        listings[key]?.threads += keepingOutLeft(page.rows, in: key, fresh: false, since: since).filter { !listed.contains($0.id) }
        listings[key]?.nextPage = page.next
        askAttachmentFlags(key)
    }

    /// What `refresh` keeps up besides its rows, for a list of messages: the account's
    /// mailboxes and counts, and for an inbox its conversations as kept, which notifications
    /// and the first sync go by. Network.
    func refreshBehindMessages(_ key: ListingKey) async {
        let started = clock.now()
        let isInbox = key.mailbox == .inbox
        if isInbox { await checkFirstSync(key.account) }
        let labels = countedLabels(key.account)
        let fetched = await engine(for: key.account) { engine -> ([MailboxEntry], [LabelCount]) in
            if isInbox { _ = try engine.refreshKept(key) }
            return (try engine.mailboxes(accountId: key.account), try engine.countsNow(key.account, labels))
        }
        if isInbox { finishFirstSync(key.account, loaded: fetched != nil) }
        guard let (boxes, counts) = fetched else { return }
        reached(key.account)
        if isInbox {
            inboxCurrentSince[key.account] = started
            fileSentCopies(afterCheckOf: key.account)
        }
        mailboxes[key.account] = boxes
        setCounts(counts, for: key.account)
    }

    // MARK: Every account's

    /// The accounts of the Space shown that have `mailbox`, as the engine's own every-account
    /// lists take them.
    func accounts(with mailbox: Mailbox) -> [Account.ID] {
        let split = SplitCategory(mailbox)
        return spaceAccounts.filter { account in
            if let split { return splits(account.id).contains(split) }
            return mailbox != .important || account.kind == .gmail
        }.map(\.id)
    }

    /// Each of `asked`'s messages side by side: from where it says, that many. Nil for an
    /// account that failed. Network.
    private func messages(
        _ mailbox: Mailbox, of asked: [Account.ID: (page: String?, limit: UInt32)]
    ) async -> [Account.ID: (rows: [MailThread], next: String?)?] {
        let tasks = asked.map { id, from in
            (id, Task { await messages(ListingKey(account: id, mailbox: mailbox), from: from.page, limit: from.limit) })
        }
        var pages: [Account.ID: (rows: [MailThread], next: String?)?] = [:]
        for (id, task) in tasks { pages.updateValue(await task.value, forKey: id) }
        return pages
    }

    /// Every account's messages in `mailbox` up to date, newest first: each account's asked
    /// for by itself, as the engine lists no two together. One that cannot be reached keeps
    /// the rows it had. Network.
    func refreshEveryMessages(_ mailbox: Mailbox, again: Bool = false) async {
        let key = ListingKey.every(mailbox)
        guard listings[key]?.isRefreshing != true else { return }
        let (space, generation) = (spaceGeneration, rowsGeneration)
        listings[key, default: Listing()].isRefreshing = true
        defer { if space == spaceGeneration, generation == rowsGeneration { listings[key]?.isRefreshing = false } }
        let ids = accounts(with: mailbox)
        let before = Dictionary(grouping: listings[key]?.threads ?? [], by: \.id.account).mapValues(\.count)
        let asked = ids.map { ($0, (page: String?.none, limit: Self.messagesAsked(listed: before[$0] ?? 0))) }
        let since = startListing()
        let pages = await messages(mailbox, of: Dictionary(uniqueKeysWithValues: asked))
        guard space == spaceGeneration, generation == rowsGeneration, var listing = listings[key] else { return }
        if !ids.isEmpty, pages.values.allSatisfy({ $0 == nil }) {
            listings[key]?.isUnavailable = listing.threads.isEmpty && !listing.isFresh
            return
        }
        let listed = Dictionary(grouping: listing.threads, by: \.id.account)
        var next = (everyMessagesNext[mailbox] ?? [:]).filter { ids.contains($0.key) }
        var fresh: [MailThread] = []
        var older: [MailThread] = []
        var isWhole = true
        for id in ids {
            let had = listed[id] ?? []
            guard let page = pages[id] ?? nil else {
                older += had
                isWhole = false
                continue
            }
            let whole = page.next == nil
            let kept = again ? [] : Self.olderThan(page.rows, listed: had, whole: whole)
            fresh += page.rows
            older += kept
            if kept.isEmpty { next[id] = page.next }
            if !whole { isWhole = false }
        }
        everyMessagesNext[mailbox] = next
        listing.threads = (keepingOutLeft(fresh, in: key, fresh: isWhole, since: since) + older).sorted { $0.date > $1.date }
        listing.nextPage = next.isEmpty ? nil : Self.moreMessages
        listing.isFresh = true
        listing.isUnavailable = false
        listings[key] = listing
        askAttachmentFlags(key)
    }

    /// A page more of each account's messages in `mailbox`. Network.
    func loadMoreEveryMessages(_ mailbox: Mailbox) async {
        let key = ListingKey.every(mailbox)
        let asked = everyMessagesNext[mailbox] ?? [:]
        guard !asked.isEmpty, let listing = listings[key], !listing.isLoadingMore else { return }
        let (space, generation) = (spaceGeneration, rowsGeneration)
        listings[key]?.isLoadingMore = true
        defer { if space == spaceGeneration, generation == rowsGeneration { listings[key]?.isLoadingMore = false } }
        let since = startListing()
        let pages = await messages(mailbox, of: asked.mapValues { (page: $0, limit: UInt32(Self.messagesPage)) })
        guard space == spaceGeneration, generation == rowsGeneration, listings[key] != nil else { return }
        var next = everyMessagesNext[mailbox] ?? [:]
        var added: [MailThread] = []
        for (id, page) in pages {
            // Listed afresh meanwhile: this page is no longer the one after what is listed.
            guard let page, next[id] == asked[id] else { continue }
            added += page.rows
            next[id] = page.next
        }
        everyMessagesNext[mailbox] = next
        // Read before the change: `listings` read while it is being changed stops the app.
        let current = listings[key]?.threads ?? []
        let listed = Set(current.map(\.id))
        let rows = keepingOutLeft(added, in: key, fresh: false, since: since).filter { !listed.contains($0.id) }
        listings[key]?.threads = (current + rows).sorted { $0.date > $1.date }
        listings[key]?.nextPage = next.isEmpty ? nil : Self.moreMessages
        askAttachmentFlags(key)
    }

    // MARK: Changes

    /// A change took more than the row it was made on (a conversation snoozed or brought
    /// back, a sender blocked): the lists of messages shown are fetched from the start.
    /// Nothing for a conversation's row. Network.
    func relistMessages(after id: MailThread.ID) async {
        guard id.isMessage else { return }
        for key in Set([inboxKey, lastShown].compactMap(\.self)) where listsMessages(key.mailbox) {
            if key.isEveryAccount {
                await refreshEveryMessages(key.mailbox, again: true)
            } else if key.account == id.account {
                await refreshMessages(key, again: true)
            }
        }
    }

    /// Conversations turned on or off: no list, page or result of the other kind stays.
    func forgetRows() {
        rowsGeneration += 1
        spaceGeneration += 1
        everyPerAccount = [:]
        allInboxesParts = [:]
        everyMessagesNext = [:]
        left = []
        preparing?.cancel()
        readingAhead?.cancel()
        listings = [:]
        forgetSenderGroups()
        selection = nil
        searchResults = []
        searchNextPages = [:]
    }

    /// `forgetRows`, then what is shown is listed again. Network.
    func rowsChanged() async {
        // Showing the inbox makes it the list shown last.
        let shown = lastShown
        forgetRows()
        guard phase == .signedIn else { return }
        await showInbox()
        if let shown, shown != inboxKey, accounts.contains(where: { $0.id == shown.account }) || shown.isEveryAccount {
            lastShown = shown
            await refreshListing(shown)
        }
    }
}
