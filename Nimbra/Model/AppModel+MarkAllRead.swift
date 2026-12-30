import Foundation
import NimbraCore

/// Mark all as read (a list's More): every unread conversation of the list, those of the
/// pages not loaded yet too. What is listed changes at once, with its counts, and Undo is
/// there from the start; the rest is marked page by page as it loads. Undo stops it and
/// reverses all of it.
extension AppModel {
    /// Whether the list has unread mail, listed or only counted: Mark all as read is offered.
    func hasUnread(in key: ListingKey) -> Bool {
        if listings[key]?.threads.contains(where: \.isUnread) == true { return true }
        return sources(of: key).contains { unreadCounted(in: $0) > 0 }
    }

    /// Marks the list's unread conversations as read, loading the rest of it up to
    /// `selectAllMost` of each account. When some may be left (that limit, or a page that
    /// did not come), the toast says only the first were marked. Network.
    func markAllRead(in key: ListingKey) async {
        guard markingAllRead[key] == nil else { return }
        let run = MarkAllReadRun()
        markingAllRead[key] = run
        defer {
            markingAllRead[key] = nil
            bulkStops.remove(run.id)
        }

        let sources = sources(of: key)
        // An every-account list stops short of what each account has: theirs are loaded instead.
        let partly = sources.filter { !listsAllUnread(of: $0, shownIn: key) }
        let listed = listings[key]?.threads.count(where: \.isUnread) ?? 0
        run.expected = max(listed, sources.reduce(0) { $0 + unreadCounted(in: $1) })
        let running = Toast(icon: .mailOpen, text: BulkWords.running(.apply(.markRead), count: run.expected, undoing: false), duration: nil, progress: 0)
        run.toast = running.id
        show(running, undo: { [weak self] in self?.stopMarking(run) })

        await markListed(in: key, wholeOf: sources.filter { !partly.contains($0) }, for: run)
        var isWhole = true
        for source in partly {
            let whole = await markRest(of: source, shownIn: key, for: run)
            if whole, !run.isStopped { clearCounts(of: source, in: run) }
            isWhole = isWhole && whole
        }

        let result = BulkResult(action: .apply(.markRead), went: run.went, failed: run.failed, stopped: [])
        if run.isStopped {
            await undoBulk(result)
        } else if run.marked.isEmpty {
            // Nothing was unread after all: only the counts were behind.
            if toast?.id == running.id { dismissToast() }
        } else {
            let words = BulkWords.summary(result, undoing: false, isWhole: isWhole, now: clock.now())
            let shown = Toast(icon: run.failed.isEmpty ? .mailOpen : .alert, text: words, duration: Toast.telling)
            var undo: (@MainActor () async -> Void)?
            if !run.went.isEmpty {
                undo = { [weak self] in
                    guard let self else { return }
                    self.restoreCounts(of: run)
                    await self.undoBulk(result)
                }
            }
            show(shown, undo: undo)
        }
    }

    /// Undo while it runs: all of it is unread again at once, and nothing more goes out.
    /// What went is reversed once the batch on its way is back.
    private func stopMarking(_ run: MarkAllReadRun) {
        run.isStopped = true
        bulkStops.insert(run.id)
        putBack(run.marked)
        restoreCounts(of: run)
    }

    /// The accounts' own lists behind `key`: itself, or each account's that has the mailbox.
    private func sources(of key: ListingKey) -> [ListingKey] {
        guard key.isEveryAccount else { return [key] }
        let category = SplitCategory(key.mailbox)
        return spaceAccounts
            .filter { account in category.map { splits(account.id).contains($0) } ?? true }
            .map { ListingKey(account: $0.id, mailbox: key.mailbox) }
    }

    /// Marks what `list` shows as unread now: here at once, then on the server. `wholeOf`:
    /// the accounts' lists it shows all the unread mail of.
    private func markListed(in list: ListingKey, wholeOf whole: [ListingKey] = [], for run: MarkAllReadRun) async {
        guard !run.isStopped else { return }
        let unread = bulkItems((listings[list]?.threads ?? []).filter(\.isUnread).map(\.id))
        reflect(.apply(.markRead), on: unread)
        // A page asked for before the server took a change lists it as unread once more.
        let marked = Set(run.marked.map(\.id))
        let items = unread.filter { !marked.contains($0.id) }
        run.marked += items
        for (account, theirs) in Dictionary(grouping: items, by: \.id.account) {
            lowerCounts(of: ListingKey(account: account, mailbox: list.mailbox), by: theirs.count, in: run)
        }
        for source in whole { clearCounts(of: source, in: run) }
        guard !items.isEmpty else { return }
        let result = await runQuietly(.apply(.markRead), items: items, job: run.id)
        run.went += result.went
        run.failed += result.failed
        if toast?.id == run.toast { toast?.progress = min(1, Double(run.went.count) / Double(max(1, run.expected))) }
    }

    /// Loads an account's list, marking each page, until all that is unread was listed;
    /// false when some may be missing.
    private func markRest(of source: ListingKey, shownIn key: ListingKey, for run: MarkAllReadRun) async -> Bool {
        await settled(source, for: run)
        if !run.isStopped, source != key || listings[source]?.isFresh != true {
            await refresh(source)
            await markListed(in: source, for: run)
        }
        while !run.isStopped {
            await settled(source, for: run)
            if listsAllUnread(of: source, shownIn: source) { return true }
            guard let listing = listings[source], listing.isFresh, let page = listing.nextPage,
                  listing.threads.count < Self.selectAllMost else { return false }
            await loadMore(source)
            // The page did not come (offline, or refused): stop rather than ask again.
            if listings[source]?.nextPage == page { return false }
            await markListed(in: source, for: run)
        }
        return false
    }

    /// Waits for a page or a refresh already on its way: another asked for meanwhile is dropped.
    private func settled(_ source: ListingKey, for run: MarkAllReadRun) async {
        while !run.isStopped, let listing = listings[source], listing.isRefreshing || listing.isLoadingMore {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Whether `shown` is known to list every unread conversation of an account's list: it
    /// lists all of it, or as many unread as the server counts.
    private func listsAllUnread(of source: ListingKey, shownIn shown: ListingKey) -> Bool {
        guard let listing = listings[shown], listing.isFresh else { return false }
        if shown == source, listing.nextPage == nil { return true }
        // Every account's list brings its accounts' counts up to date for the inbox alone.
        guard shown == source || source.mailbox == .inbox, countsAllUnread(in: source) else { return false }
        let listed = listing.threads.count { $0.isUnread && $0.id.account == source.account }
        return listed >= unreadCounted(in: source)
    }

    /// Whether the count of an account's list covers every unread row in it. Not a list of
    /// messages (conversations are counted), nor Other (its mail of no category is not
    /// counted), nor categories outside Gmail (counted only as far back as mail is indexed).
    private func countsAllUnread(in source: ListingKey) -> Bool {
        guard !listsMessages(source.mailbox), source.mailbox != .other else { return false }
        if SplitCategory(source.mailbox) != nil, account(source.account)?.kind != .gmail { return false }
        let labels = source.mailbox.countedLabels
        return !labels.isEmpty && labels.allSatisfy { unread[source.account]?[$0] != nil }
    }

    // MARK: Counts

    private func unreadCounted(in source: ListingKey) -> Int {
        source.mailbox.countedLabels.reduce(0) { $0 + (unread[source.account]?[$1] ?? 0) }
    }

    /// Takes `count` conversations off a list's count, and off the inbox's for a category's.
    private func lowerCounts(of source: ListingKey, by count: Int, in run: MarkAllReadRun) {
        var left = count
        for label in source.mailbox.countedLabels where left > 0 {
            left -= lower(label, of: source.account, by: left, in: run)
        }
        if SplitCategory(source.mailbox) != nil { lower("INBOX", of: source.account, by: count, in: run) }
    }

    /// All of a list is read: nothing is left to count in it, nor in an inbox's categories.
    private func clearCounts(of source: ListingKey, in run: MarkAllReadRun) {
        let left = unreadCounted(in: source)
        if left > 0 { lowerCounts(of: source, by: left, in: run) }
        guard source.mailbox == .inbox else { return }
        for label in splits(source.account).flatMap(\.labelIDs) { lower(label, of: source.account, by: .max, in: run) }
    }

    /// The engine counts only the inbox again after a change: until the next check for mail,
    /// the other counts kept on the device are older than these (`newerCounts`).
    @discardableResult
    private func lower(_ label: String, of account: Account.ID, by count: Int, in run: MarkAllReadRun) -> Int {
        guard let now = unread[account]?[label], now > 0 else { return 0 }
        let taken = min(now, count)
        unread[account]?[label] = now - taken
        run.lowered[account, default: [:]][label, default: 0] += taken
        if label != "INBOX" { newerCounts[account, default: []].insert(label) }
        return taken
    }

    private func restoreCounts(of run: MarkAllReadRun) {
        for (account, labels) in run.lowered {
            for (label, taken) in labels { unread[account]?[label, default: 0] += taken }
        }
        run.lowered = [:]
    }
}

/// A list being marked as read, page after page (`AppModel.markAllRead`).
final class MarkAllReadRun {
    let id = UUID()
    /// The toast that shows how far it is.
    var toast: UUID?
    /// How many it should mark, as far as is known.
    var expected = 0
    /// Undo was tapped: nothing more is loaded or sent.
    var isStopped = false
    /// What was marked here, as it was before, and what became of it.
    var marked: [BulkItem] = []
    var went: [BulkItem] = []
    var failed: [(item: BulkItem, reason: String)] = []
    /// What was taken off each account's counts, to put back.
    var lowered: [Account.ID: [String: Int]] = [:]
}
