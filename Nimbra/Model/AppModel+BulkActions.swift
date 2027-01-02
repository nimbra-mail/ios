import Foundation
import NimbraCore

/// Actions on many conversations at once (a selection), as one job, the owner's design
/// for the Mac's action queue: the rows change or leave at once; the server is told a
/// batch at a time (`applyMany`, `relabelMany`), one account's batch after another, while
/// the toast shows how far it is. Stop ends only what has not gone out: those are put
/// back here and nothing is sent for them, never an inverse change. Undo reverses
/// everything that went out (queued offline included) as one inverse job. A thread the
/// server refused is put back, and the toast says how many and why. Jobs run one after
/// another, so an Undo never overtakes what it undoes.
extension AppModel {
    /// Runs `action` on `ids` as one job, and returns how it went (nil: none of them is
    /// shown here any more).
    @discardableResult
    func runBulk(_ action: BulkAction, on ids: [MailThread.ID]) async -> BulkResult? {
        let items = bulkItems(ids)
        guard !items.isEmpty else { return nil }
        reflect(action, on: items)
        return await enqueue(action, items: items, undoing: nil)
    }

    /// Undo of a job: what went out is listed again as it was at once, and the inverse is
    /// sent as a job of its own (no Undo of its own). Nil when nothing reverses it.
    @discardableResult
    func undoBulk(_ result: BulkResult) async -> BulkResult? {
        guard let inverse = result.action.inverse, !result.went.isEmpty else { return nil }
        putBack(result.went)
        return await enqueue(inverse, items: result.went, undoing: result.action)
    }

    /// Stop: the job sends nothing more; what has not gone out is put back as it stops.
    func cancelBulk(_ job: UUID) {
        guard bulkRuns[job] != nil else { return }
        bulkStops.insert(job)
    }

    /// Undo tapped while the job runs: it stops as Stop would, then all it made is
    /// undone.
    private func undoWhileRunning(_ job: UUID) async {
        guard let run = bulkRuns[job] else { return }
        bulkStops.insert(job)
        bulkUndoAsked.insert(job)
        let result = await run.value
        await undoBulk(result)
    }

    // MARK: The job

    private func enqueue(_ action: BulkAction, items: [BulkItem], undoing: BulkAction?) async -> BulkResult {
        let job = UUID()
        let words = BulkWords.running(action, count: items.count, undoing: undoing != nil)
        let running = Toast(icon: action.icon, text: words, duration: nil, progress: 0)
        let canUndo = undoing == nil && action.inverse != nil
        var undoRunning: (@MainActor () async -> Void)?
        if canUndo {
            undoRunning = { [weak self] in
                guard let self else { return }
                await self.undoWhileRunning(job)
            }
        }
        let cancel: @MainActor () async -> Void = { [weak self] in self?.cancelBulk(job) }
        show(running, undo: undoRunning, cancel: cancel)
        let previous = bulkTail
        let noted = noteChanged(items, action)
        let run = Task { () -> BulkResult in
            // After the job before it: an Undo waits for what it undoes.
            await previous?.value
            return await self.perform(job, action, items: items, undoing: undoing, toast: running.id, noted: noted)
        }
        bulkRuns[job] = run
        bulkTail = Task { _ = await run.value }
        let result = await run.value
        if bulkUndoAsked.remove(job) == nil {
            // Undo was not asked while it ran: say how it went, with Undo.
            let summary = BulkWords.summary(result, undoing: undoing != nil, now: clock.now())
            let failed = !result.failed.isEmpty
            let shown = Toast(icon: failed ? .alert : undoing == nil ? action.icon : .undo, text: summary, duration: Toast.telling)
            var undo: (@MainActor () async -> Void)?
            if canUndo, !result.went.isEmpty {
                undo = { [weak self] in
                    guard let self else { return }
                    await self.undoBulk(result)
                }
            }
            show(shown, undo: undo)
        }
        bulkRuns[job] = nil
        bulkStops.remove(job)
        return result
    }

    /// `action` on `items` in its turn among the jobs, with nothing said of it: for work that
    /// shows its own toast. `job` in `bulkStops` stops it.
    func runQuietly(_ action: BulkAction, items: [BulkItem], job: UUID) async -> BulkResult {
        let previous = bulkTail
        let noted = noteChanged(items, action)
        let run = Task { () -> BulkResult in
            await previous?.value
            return await self.perform(job, action, items: items, undoing: nil, toast: job, noted: noted)
        }
        bulkTail = Task { _ = await run.value }
        return await run.value
    }

    /// Read, unread and starred are kept on the lists on their way too (`AppModel+Changed`).
    private func noteChanged(_ items: [BulkItem], _ action: BulkAction) -> [MailThread.ID: UUID] {
        guard case .apply(let change) = action else { return [:] }
        return noteChanged(items.map(\.id), change)
    }

    private func perform(
        _ job: UUID, _ action: BulkAction, items: [BulkItem], undoing: BulkAction?, toast toastID: UUID, noted: [MailThread.ID: UUID]
    ) async -> BulkResult {
        var went: [BulkItem] = []
        var failed: [(item: BulkItem, reason: String)] = []
        var stopped: [BulkItem] = []
        var sent = 0
        for batch in Self.batches(items, size: max(1, bulkBatchSize)) {
            guard !bulkStops.contains(job) else {
                stopped += batch
                continue
            }
            let account = batch[0].id.account
            let outcomes = await send(action, account: account, ids: batch.map(\.id.thread))
            var madeThere = false
            for (index, item) in batch.enumerated() {
                let outcome = index < outcomes.count ? outcomes[index] : .failed(reason: String(localized: "Something went wrong. Try again."))
                switch outcome {
                case .done:
                    went.append(item)
                    madeThere = true
                case .queued:
                    // Offline: it waits on the device and is made once the server can be reached.
                    went.append(item)
                    isOffline = true
                case .failed(let reason):
                    failed.append((item, reason))
                }
            }
            hadChange(batch.compactMap { noted[$0.id] })
            if madeThere { reached(account) }
            sent += batch.count
            if toast?.id == toastID { toast?.progress = Double(sent) / Double(items.count) }
        }
        let back = failed.map(\.item) + stopped
        forgetChange(back.compactMap { noted[$0.id] })
        if !back.isEmpty {
            // An Undo's thread that stays as it was goes out again.
            if let undoing { reflect(undoing, on: back) } else { putBack(back) }
        }
        await settle(action, went: went)
        return BulkResult(action: action, went: went, failed: failed, stopped: stopped)
    }

    /// The job's threads in batches: each account's in turn, in their order, at most `size`
    /// a batch.
    nonisolated static func batches(_ items: [BulkItem], size: Int) -> [[BulkItem]] {
        var accounts: [Account.ID] = []
        var byAccount: [Account.ID: [BulkItem]] = [:]
        for item in items {
            if byAccount[item.id.account] == nil { accounts.append(item.id.account) }
            byAccount[item.id.account, default: []].append(item)
        }
        return accounts.flatMap { account in
            let all = byAccount[account] ?? []
            return stride(from: 0, to: all.count, by: size).map { Array(all[$0..<min($0 + size, all.count)]) }
        }
    }

    /// One batch to the engine; a call that failed whole fails each of its threads, with why.
    private func send(_ action: BulkAction, account: Account.ID, ids: [String]) async -> [ThreadOutcome] {
        guard let host else { return ids.map { _ in .failed(reason: MailError.offline.message) } }
        do throws(MailError) {
            return try await host.call { try Self.send(action, with: $0, account: account, ids: ids) }
        } catch {
            handle(error, account: account, report: false)
            return ids.map { _ in .failed(reason: error.message) }
        }
    }

    /// The engine's calls for one batch. Move to puts the label on first, then takes those
    /// it labelled out of the inbox, so none is archived unlabelled (as on the Mac); its
    /// Undo goes the other way. Snoozes go a thread at a time (there is no batch for them).
    nonisolated static func send(_ action: BulkAction, with engine: any MailEngine, account: String, ids: [String]) throws -> [ThreadOutcome] {
        switch action {
        case .apply(let change), .restore(let change, _):
            return try engine.applyMany(accountId: account, threadIds: ids, action: change)
        case .label(let label):
            return try engine.relabelMany(accountId: account, threadIds: ids, add: [label.id], remove: [])
        case .unlabel(let label):
            return try engine.relabelMany(accountId: account, threadIds: ids, add: [], remove: [label.id])
        case .move(let label, let leaves):
            let labelled = try engine.relabelMany(accountId: account, threadIds: ids, add: [label.id], remove: [])
            guard leaves else { return labelled }
            return try then(labelled, ids) { try engine.applyMany(accountId: account, threadIds: $0, action: .done) }
        case .unmove(let label, let leaves):
            guard leaves else { return try engine.relabelMany(accountId: account, threadIds: ids, add: [], remove: [label.id]) }
            let back = try engine.applyMany(accountId: account, threadIds: ids, action: .moveToInbox)
            return try then(back, ids) { try engine.relabelMany(accountId: account, threadIds: $0, add: [], remove: [label.id]) }
        case .snooze(let until, let onlyIfNoReply):
            return ids.map { id in
                outcome { try engine.snooze(accountId: account, threadId: id, untilMs: until.milliseconds, onlyIfNoReply: onlyIfNoReply) }
            }
        case .unsnooze:
            return ids.map { id in outcome { try engine.unsnooze(accountId: account, threadId: id) } }
        }
    }

    /// A second step for the threads the first one made: its outcome takes the place of
    /// theirs (queued in either is queued).
    nonisolated private static func then(_ first: [ThreadOutcome], _ ids: [String], _ next: ([String]) throws -> [ThreadOutcome]) rethrows -> [ThreadOutcome] {
        let made = ids.indices.filter { index in
            guard index < first.count else { return false }
            if case .failed = first[index] { return false }
            return true
        }
        guard !made.isEmpty else { return first }
        let second = try next(made.map { ids[$0] })
        var outcomes = first
        for (step, index) in made.enumerated() where step < second.count {
            switch (first[index], second[step]) {
            case (_, .failed): outcomes[index] = second[step]
            case (.queued, _), (_, .queued): outcomes[index] = .queued
            default: outcomes[index] = .done
            }
        }
        return outcomes
    }

    nonisolated private static func outcome(_ work: () throws -> Void) -> ThreadOutcome {
        do {
            try work()
            return .done
        } catch {
            return .failed(reason: MailError(error).message)
        }
    }

    /// After a job: the counts, notifications of what was read or left, and snoozes.
    private func settle(_ action: BulkAction, went: [BulkItem]) async {
        guard !went.isEmpty else { return }
        let accounts = Set(went.map(\.id.account))
        for account in accounts { await loadCachedCounts(account) }
        switch action {
        case .snooze, .unsnooze:
            for account in accounts { await loadSnoozed(account) }
            await scheduleSnoozeReturns()
            // A message's row takes its whole conversation with it.
            for account in accounts {
                if let item = went.first(where: { $0.id.account == account && $0.id.isMessage }) { await relistMessages(after: item.id) }
            }
        default:
            break
        }
        // MARK: Notifications: read or out of the inbox, its notification goes too.
        if action == .apply(.markRead) || action.removesEverywhere || action.leavesInbox {
            await withdrawNotifications(of: Set(went.map(\.id)))
        }
    }

    // MARK: Delete forever

    /// Deletes many threads for good (Trash's selection), asked first by the list: they leave
    /// at once, one call each (there is no batch for it); a refused one comes back. Gmail
    /// needing its full mail access first stops it, with those not deleted put back. No Undo.
    /// Network.
    @discardableResult
    func deleteForever(_ ids: [MailThread.ID]) async -> DeleteOutcome {
        guard let host else { return .failed }
        let items = bulkItems(ids)
        guard !items.isEmpty else { return .failed }
        deletingForever += 1
        defer { deletingForever -= 1 }
        removeEverywhere(Set(items.map(\.id)))
        var deleted: [BulkItem] = []
        var back: [BulkItem] = []
        var reasons: [String] = []
        for (index, item) in items.enumerated() {
            let id = item.id
            do throws(MailError) {
                try await host.call { try $0.deleteThread(accountId: id.account, threadId: id.thread) }
                deleted.append(item)
            } catch .notFound {
                // Gone from the server already: deleted all the same.
                deleted.append(item)
            } catch .needsFullAccess {
                putBack(back + items[index...])
                return .needsFullAccess
            } catch {
                handle(error, account: id.account, report: false)
                back.append(item)
                reasons.append(error.message)
            }
        }
        putBack(back)
        for item in deleted { forgetLeftOutsideBins(item.id) }
        let accounts = Set(deleted.map(\.id.account))
        for account in accounts {
            reached(account)
            snoozedThreads[account]?.removeAll { thread in deleted.contains { $0.id == thread.id } }
            await loadCachedCounts(account)
        }
        var words: [String] = []
        if !deleted.isEmpty { words.append(String(localized: "\(deleted.count) deleted forever")) }
        if let reason = reasons.first {
            let shown = reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            words.append(String(localized: "\(reasons.count) couldn’t be changed: \(shown)"))
        }
        show(Toast(icon: reasons.isEmpty ? .trash : .alert, text: words.joined(separator: ". "), duration: Toast.telling))
        return deleted.isEmpty ? .failed : .deleted
    }

    // MARK: Shown here

    /// Each thread as shown now, and where it is listed.
    func bulkItems(_ ids: [MailThread.ID]) -> [BulkItem] {
        let wanted = Set(ids)
        var places: [MailThread.ID: [ListingKey: Int]] = [:]
        var shown: [MailThread.ID: MailThread] = [:]
        for (key, listing) in listings {
            for (index, thread) in listing.threads.enumerated() where wanted.contains(thread.id) {
                places[thread.id, default: [:]][key] = index
                if shown[thread.id] == nil { shown[thread.id] = thread }
            }
        }
        var seen: Set<MailThread.ID> = []
        return ids.compactMap { id in
            guard seen.insert(id).inserted, let thread = shown[id] ?? self.thread(id) else { return nil }
            let found = groupSearches.filter { $0.value.found.contains { $0.id == id } }.map(\.key)
            return BulkItem(thread: thread, places: places[id] ?? [:], found: found)
        }
    }

    /// Shows `action` on the threads at once: changed, or out of the lists it takes them
    /// from (kept out of what those lists bring back until the server agrees).
    func reflect(_ action: BulkAction, on items: [BulkItem]) {
        let ids = Set(items.map(\.id))
        if action.removesEverywhere {
            removeEverywhere(ids)
            return
        }
        switch action {
        case .apply(let change):
            if let rowChange = change.rowChange { updateMany(ids, rowChange) }
        case .restore(_, let from): takeOut(ids) { $0.mailbox == from }
        case .snooze, .unsnooze: break
        case .label(let label):
            updateMany(ids) { if !$0.labels.contains(label.name) { $0.labels.append(label.name) } }
        case .unlabel(let label):
            updateMany(ids) { $0.labels.removeAll { $0 == label.name } }
            takeOut(ids) { $0.mailbox == .label(id: label.id) }
        case .move(let label, let leaves):
            updateMany(ids) { if !$0.labels.contains(label.name) { $0.labels.append(label.name) } }
            if leaves { takeOut(ids) { $0.mailbox.isInboxLike } }
        case .unmove(let label, _):
            updateMany(ids) { $0.labels.removeAll { $0 == label.name } }
            takeOut(ids) { $0.mailbox == .label(id: label.id) }
        }
    }

    /// The threads listed again where they were, as they were (flags and labels too).
    func putBack(_ items: some Collection<BulkItem>) {
        guard !items.isEmpty else { return }
        let ids = Set(items.map(\.id))
        left.removeAll { ids.contains($0.id) }
        // Each list's in its old order, so every thread lands where it was.
        var byKey: [ListingKey: [(index: Int, thread: MailThread)]] = [:]
        for item in items {
            for (key, index) in item.places { byKey[key, default: []].append((index, item.thread)) }
        }
        for (key, entries) in byKey where listings[key] != nil {
            var threads = listings[key]?.threads ?? []
            let listed = Set(threads.map(\.id))
            for entry in entries.sorted(by: { $0.index < $1.index }) where !listed.contains(entry.thread.id) {
                threads.insert(entry.thread, at: min(entry.index, threads.count))
            }
            listings[key]?.threads = threads
        }
        for item in items {
            for ref in item.found where groupSearches[ref]?.found.contains(where: { $0.id == item.id }) == false {
                groupSearches[ref]?.found.append(item.thread)
            }
        }
        let before = Dictionary(items.map { ($0.id, $0.thread) }, uniquingKeysWith: { first, _ in first })
        updateMany(ids) { thread in
            guard let was = before[thread.id] else { return }
            thread.isUnread = was.isUnread
            thread.isStarred = was.isStarred
            thread.labels = was.labels
        }
    }

    /// `update` for many threads, each list looked through once.
    private func updateMany(_ ids: Set<MailThread.ID>, _ change: (inout MailThread) -> Void) {
        for key in listings.keys {
            guard var threads = listings[key]?.threads, threads.contains(where: { ids.contains($0.id) }) else { continue }
            for index in threads.indices where ids.contains(threads[index].id) { change(&threads[index]) }
            listings[key]?.threads = threads
        }
        for id in ids where opened[id] != nil { change(&opened[id]!) }
        for index in searchResults.indices where ids.contains(searchResults[index].id) { change(&searchResults[index]) }
        for (ref, search) in groupSearches {
            for index in search.found.indices where ids.contains(search.found[index].id) { change(&groupSearches[ref]!.found[index]) }
        }
    }

    /// `remove` for many threads: out of every list, the open ones and the search's.
    private func removeEverywhere(_ ids: Set<MailThread.ID>) {
        takeOut(ids) { _ in true }
        for id in ids {
            opened[id] = nil
            readRows[id] = nil
        }
        searchResults.removeAll { ids.contains($0.id) }
    }

    /// Takes the threads out of the lists `from` picks, keeping them out of what those
    /// lists bring back until the server's agree (`AppModel+Left`).
    private func takeOut(_ ids: Set<MailThread.ID>, from picks: (ListingKey) -> Bool) {
        var from: [MailThread.ID: [ListingKey]] = [:]
        for key in listings.keys where picks(key) {
            guard let threads = listings[key]?.threads, threads.contains(where: { ids.contains($0.id) }) else { continue }
            for thread in threads where ids.contains(thread.id) { from[thread.id, default: []].append(key) }
            listings[key]?.threads = threads.filter { !ids.contains($0.id) }
        }
        for (id, keys) in leaveFound(ids, from: picks) { from[id, default: []] += keys }
        for (id, keys) in from { noteLeft(id, from: keys) }
    }
}

private extension BulkAction {
    /// Out of the inbox (a move from it).
    var leavesInbox: Bool {
        if case .move(_, true) = self { return true }
        return false
    }
}
