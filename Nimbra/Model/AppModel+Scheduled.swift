import Foundation
import NimbraCore

/// The Scheduled list: the Send later messages of an account, or of every account of the
/// Space, and what is done to one. Each change is made under `SendLaterLock`, on what the
/// engine lists by then and not on what is shown, so a message that is being sent is never
/// moved, sent again or said to be cancelled.
extension AppModel {
    // MARK: The list

    /// An account's Send later messages, soonest first.
    func scheduled(in account: Account.ID) -> [ScheduledItem] {
        (scheduledSends[account] ?? []).map { ScheduledItem(account: account, send: $0) }.sorted { $0.send.atMs < $1.send.atMs }
    }

    /// Every account's of the Space shown, soonest first.
    var scheduledInSpace: [ScheduledItem] {
        spaceAccounts.flatMap { scheduled(in: $0.id) }.sorted { $0.send.atMs < $1.send.atMs }
    }

    /// What a Scheduled list has: one account's, or every one's of the Space.
    func scheduled(in list: ScheduledList) -> [ScheduledItem] {
        list.account.map { scheduled(in: $0) } ?? scheduledInSpace
    }

    /// Disk.
    func loadScheduled(_ account: Account.ID) async {
        guard let list = await engine(for: account, work: { try $0.scheduledSends(accountId: account) }) else { return }
        scheduledSends[account] = list
        let listed = Set(list.map(\.draftId))
        scheduledPreviews = scheduledPreviews.filter { $0.key.account != account || listed.contains($0.key.draft) }
    }

    /// A Scheduled list as the engine has it. Disk.
    func loadScheduled(_ list: ScheduledList) async {
        if let account = list.account { await loadScheduled(account) } else { await loadScheduledInSpace() }
    }

    /// Who the messages of a list are to and what they say, from their drafts: the ones not
    /// read yet, or all of them `again`. One that cannot be read keeps what was known. Network.
    func loadScheduledPreviews(_ list: ScheduledList, again: Bool = false) async {
        for item in scheduled(in: list) where again || scheduledPreviews[item.id] == nil {
            guard !Task.isCancelled else { return }
            let (account, id) = (item.account, item.send.draftId)
            let read = await engine(for: account) { engine -> ScheduledPreview in
                let draft = try engine.draft(accountId: account, draftId: id)
                var names: [String: String] = [:]
                for person in Recipients.people(draft.to) + Recipients.people(draft.cc) where person.name == person.email {
                    // Only the name shown: without one, its address says it.
                    let known = (try? engine.suggestContacts(accountId: account, query: person.email, present: [])) ?? []
                    let match = known.first { $0.address.caseInsensitiveCompare(person.email) == .orderedSame }
                    if let match, !match.name.isEmpty { names[person.email.lowercased()] = match.name }
                }
                return ScheduledPreview(draft, names: names)
            }
            // Sent, taken off or saved as another draft while it was read.
            guard let read, scheduled(in: account).contains(where: { $0.id == item.id }) else { continue }
            scheduledPreviews[item.id] = read
        }
    }

    /// Every account's of the Space shown. Disk.
    func loadScheduledInSpace() async {
        for account in spaceAccounts.map(\.id) { await loadScheduled(account) }
    }

    // MARK: Changes

    /// Takes a message off the Send later list; its draft stays in Drafts. Disk.
    func cancelScheduled(_ scheduled: ScheduledSend, account: Account.ID) async {
        let item = ScheduledItem(account: account, send: scheduled)
        guard changingScheduled.insert(item.id).inserted else { return }
        defer { changingScheduled.remove(item.id) }
        let draft = scheduled.draftId
        // Taking off what is no longer there succeeds too, so the list is looked at first.
        let wasListed = await SendLaterLock.shared.whileHeld {
            await self.engine(for: account, report: true) { engine -> Bool in
                guard try engine.scheduledSends(accountId: account).contains(where: { $0.draftId == draft }) else { return false }
                try engine.cancelScheduled(accountId: account, draftId: draft)
                return true
            }
        }
        await scheduledChanged(account)
        guard let wasListed else { return }
        show(wasListed
            ? Toast(icon: .clock, text: String(localized: "Schedule cancelled. It is in Drafts."))
            : Toast(icon: .alert, text: String(localized: "It is no longer scheduled.")))
    }

    /// Change time: the message goes at `date` instead. False (it keeps its time, or is said
    /// to be gone) when it could not be moved, or for a time that is past. Network.
    @discardableResult
    func reschedule(_ item: ScheduledItem, to date: Date) async -> Bool {
        guard date > clock.now(), changingScheduled.insert(item.id).inserted else { return false }
        defer { changingScheduled.remove(item.id) }
        let moved = await SendLaterLock.shared.whileHeld { await self.move(item, to: date.milliseconds) }
        await scheduledChanged(item.account)
        await refreshDrafts(item.account)
        guard case .moved(let send) = moved else {
            tell(moved, of: item)
            return false
        }
        let when = Date(milliseconds: send.atMs).formatted(date: .abbreviated, time: .shortened)
        show(Toast(icon: .clock, text: String(localized: "Rescheduled for \(when).")))
        return true
    }

    /// Send now: the message is due from now, and what is due is sent. The engine sends it, as
    /// at its own time: once at most, and one it could not send stays on the list. Network.
    func sendScheduledNow(_ item: ScheduledItem) async {
        guard changingScheduled.insert(item.id).inserted else { return }
        defer { changingScheduled.remove(item.id) }
        let account = item.account
        // In one go: nothing else sends what is due, or takes it off, in between.
        let (moved, reports) = await SendLaterLock.shared.whileHeld { () async -> (ScheduledMove, [ScheduledReport]) in
            let moved = await self.move(item, to: self.clock.now().milliseconds)
            guard case .moved = moved else { return (moved, []) }
            return (moved, await self.sendDue(account))
        }
        await loadPendingWork(account)
        await scheduledChanged(account)
        await refreshDrafts(account)
        guard case .moved(let send) = moved else { return tell(moved, of: item) }
        guard let report = reports.first(where: { $0.draftId == send.draftId }) else {
            tellScheduled(reports)
            // Why it cannot be protected is said by its own alert.
            await checkHeldSends(account, inBackground: false)
            guard !heldSends.contains(where: { $0.account == account && $0.draft == send.draftId }) else { return }
            show(Toast(
                icon: .alert, text: String(localized: "\(Self.quoted(item.subject)) was not sent. It stays scheduled."), duration: Toast.telling
            ))
            return
        }
        forgetDraft(report.draftId)
        tellScheduled(reports)
        let sent = ListingKey(account: account, mailbox: .sent)
        if listings[sent] != nil { await refresh(sent) }
        if listings[.every(.sent)] != nil { await refreshEvery(.sent) }
    }

    /// What became of messages that were due, said once, as they leave the list: in one toast,
    /// as a second would take the first one's place.
    func tellScheduled(_ reports: [ScheduledReport]) {
        guard phase == .signedIn, !reports.isEmpty else { return }
        var sent = 0
        var gone: [ScheduledReport] = []
        var unsure: [ScheduledReport] = []
        for report in reports {
            switch report.outcome {
            case .sent: sent += 1
            case .gone: gone.append(report)
            case .unknown: unsure.append(report)
            }
        }
        // What asks for a look comes first.
        var words = gone.map { Self.goneFromDrafts($0.subject) }
        // The server never answered: they may have gone, so the engine never sends them
        // again by itself and their drafts stay in Drafts.
        if !unsure.isEmpty { words.append(Self.maybeSentScheduled(unsure)) }
        let isAllSent = words.isEmpty
        if sent > 0 {
            words.append(sent == 1
                ? String(localized: "A scheduled message was sent.")
                : String(localized: "\(sent) scheduled messages were sent."))
        }
        let text = words.joined(separator: " ")
        show(isAllSent ? Toast(icon: .send, text: text) : Toast(icon: .alert, text: text, duration: Toast.telling))
    }

    /// A scheduled message whose draft is not there any more: sent from elsewhere, or deleted.
    /// Which of them is not known, so it is never said to be sent.
    private static func goneFromDrafts(_ subject: String) -> String {
        String(localized: "\(quoted(subject)) is no longer in Drafts: check Sent to see if it went out.")
    }

    // MARK: Moving one

    /// What came of giving a message another time.
    enum ScheduledMove: Sendable {
        case moved(ScheduledSend)
        /// It had left the list: sent, or taken off.
        case notListed
        /// Its draft is gone, so it was taken off the list.
        case gone
        /// It keeps the time it had.
        case failed(MailError)
    }

    /// Gives a message another time, under `SendLaterLock`. The engine saves its draft again
    /// to do so, which on some servers makes another draft: the old one is then taken off the
    /// list in the same step, so one message is never listed, and sent, twice. Network, but
    /// for one that is due already and stays so.
    private func move(_ item: ScheduledItem, to atMs: Int64) async -> ScheduledMove {
        guard let host else { return .failed(.notFound) }
        let account = item.account
        let id = item.send.draftId
        let now = clock.now().milliseconds
        do throws(MailError) {
            let listed = try await host.call { try $0.scheduledSends(accountId: account).first { $0.draftId == id } }
            guard let listed else { return .notListed }
            if listed.atMs == atMs || max(listed.atMs, atMs) <= now { return .moved(listed) }
            let draft: DraftMessage
            do throws(MailError) {
                draft = try await host.call { try $0.draft(accountId: account, draftId: id) }
            } catch {
                guard Self.isDraftGone(error) else { throw error }
                // Never written again from here: it was sent or deleted elsewhere.
                try await host.call { try $0.cancelScheduled(accountId: account, draftId: id) }
                return .gone
            }
            let message = asSaved(draft, account: account)
            let moved = try await host.call { try $0.scheduleAgain(accountId: account, message: message, draftId: id, atMs: atMs) }
            reached(account)
            // A row of Drafts, or the message open in Compose, goes on with the draft it is now.
            if moved.draftId != id {
                scheduledPreviews[ScheduledItem.ID(account: account, draft: moved.draftId)] = scheduledPreviews[item.id]
                savedDrafts = savedDrafts.mapValues { $0 == id ? moved.draftId : $0 }
                if let composer, composer.from == account, composer.draftID == id { composer.draftID = moved.draftId }
            }
            return .moved(moved)
        } catch {
            return .failed(error)
        }
    }

    /// Says why a message was not moved.
    func tell(_ move: ScheduledMove, of item: ScheduledItem) {
        switch move {
        case .moved: break
        case .notListed:
            show(Toast(icon: .alert, text: String(localized: "It is no longer scheduled.")))
        case .gone:
            show(Toast(icon: .alert, text: Self.goneFromDrafts(item.subject), duration: Toast.telling))
        case .failed(let error):
            handle(error, account: item.account, report: true)
            // `handle` shows no alert for it, and this was asked for.
            if error == .offline { show(Toast(icon: .alert, text: error.message)) }
        }
    }

    /// An account's Send later list, after a change to one of them.
    func scheduledChanged(_ account: Account.ID) async {
        await loadScheduled(account)
        // What left the list, or has another time, is no longer told of as held.
        let listed = (scheduledSends[account] ?? []).map { HeldSend.id(account: account, draft: $0.draftId, atMs: $0.atMs) }
        forgetHeldSends(account, but: Set(listed))
    }
}
