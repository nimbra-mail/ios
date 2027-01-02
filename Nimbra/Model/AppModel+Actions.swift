import Foundation
import NimbraCore

/// What a person does to a thread: read, star, Done, snooze. Each shows at once and goes
/// to the engine, which queues it while offline; a refusal puts the listing back as it
/// was and says why.
extension AppModel {
    func markRead(_ id: MailThread.ID) async {
        guard thread(id)?.isUnread == true else { return }
        await act(id, .markRead) { $0.isUnread = false }
    }

    func markUnread(_ id: MailThread.ID) async {
        await act(id, .markUnread) { $0.isUnread = true }
    }

    func toggleStar(_ id: MailThread.ID) async {
        let starred = thread(id)?.isStarred ?? false
        await act(id, starred ? .unstar : .star) { $0.isStarred = !starred }
    }

    /// Done: out of the inbox (archived).
    func markDone(_ id: MailThread.ID) async {
        await act(id, .done, removes: true)
    }

    // Snoozing, with its Undo: AppModel+Snooze.

    /// A thread wherever it is shown: opened, listed, snoozed or found.
    func thread(_ id: MailThread.ID) -> MailThread? {
        if let thread = opened[id] { return thread }
        for listing in listings.values {
            if let thread = listing.threads.first(where: { $0.id == id }) { return thread }
        }
        let inGroups = groupSearches.values.lazy.flatMap(\.found)
        if let thread = inGroups.first(where: { $0.id == id }) { return thread }
        return waitingMail.first { $0.id == id } ?? snoozedThreads[id.account]?.first { $0.id == id } ?? searchResults.first { $0.id == id }
    }

    /// Applies `action`: `change` (or taking the thread out) shows at once, and is undone
    /// when the engine refuses it. Nil when it was refused.
    @discardableResult
    func act(_ id: MailThread.ID, _ action: ThreadAction, removes: Bool = false, change: (inout MailThread) -> Void = { _ in }) async -> ActionOutcome? {
        let before = (listings, opened, searchResults, waitingMail)
        let found = foundCopies(of: id)
        if removes { remove(id) } else { update(id, change) }
        let noted = noteChanged([id], action)
        let outcome = await engine(for: id.account, report: true) {
            try $0.apply(accountId: id.account, threadId: id.thread, action: action)
        }
        if outcome == nil { forgetChange(noted.values) } else { hadChange(noted.values) }
        switch outcome {
        case nil:
            (listings, opened, searchResults, waitingMail) = before
            giveBack(found)
            if removes { forgetLeft(id) }
        case .done: reached(id.account)
        // Offline: it waits on the device and is made once the server can be reached.
        case .queued: isOffline = true
        }
        // The counts follow the server's; queued offline, they catch up on the next refresh.
        if outcome == .done, action == .markRead || action == .markUnread || removes {
            await loadCachedCounts(id.account)
        }
        // MARK: Notifications: read or out of the inbox, its notification goes too.
        if outcome != nil, action == .markRead || removes {
            await withdrawNotifications(of: [id])
        }
        return outcome
    }

    /// Changes a thread everywhere it is shown.
    func update(_ id: MailThread.ID, _ change: (inout MailThread) -> Void) {
        for key in listings.keys where key.account == id.account || key.isEveryAccount {
            if let index = listings[key]?.threads.firstIndex(where: { $0.id == id }) {
                change(&listings[key]!.threads[index])
            }
        }
        if opened[id] != nil { change(&opened[id]!) }
        for (ref, search) in groupSearches {
            if let index = search.found.firstIndex(where: { $0.id == id }) { change(&groupSearches[ref]!.found[index]) }
        }
        if let index = searchResults.firstIndex(where: { $0.id == id }) { change(&searchResults[index]) }
        if let index = waitingMail.firstIndex(where: { $0.id == id }) { change(&waitingMail[index]) }
    }

    /// Takes a thread out of every listing (Done, snoozed), and keeps it out of what those
    /// listings bring back until the server's agree (`AppModel+Left`).
    func remove(_ id: MailThread.ID) {
        var from: [ListingKey] = []
        for key in listings.keys where key.account == id.account || key.isEveryAccount {
            if listings[key]?.threads.contains(where: { $0.id == id }) == true { from.append(key) }
            listings[key]?.threads.removeAll { $0.id == id }
        }
        let found = leaveFound([id]) { $0.account == id.account || $0.isEveryAccount }
        for key in found[id] ?? [] where !from.contains(key) { from.append(key) }
        noteLeft(id, from: from)
        opened[id] = nil
        // Asked again: it may be in Trash or Spam now, which Search's shelves leave out.
        readRows[id] = nil
        searchResults.removeAll { $0.id == id }
        waitingMail.removeAll { $0.id == id }
    }
}
