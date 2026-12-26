import Foundation
import NimbraCore

/// Writing a message that is on the Send later list. The engine's list names a draft and its
/// time, and knows nothing of a composer: so while one is written it is never sent behind the
/// person writing it, each save keeps its time (also when the save makes another draft, as on
/// an IMAP account), and Send, Delete draft and another From take it off the list first. One
/// message is then on the list once, or not at all. It never goes to someone taken out of it:
/// it leaves the list before the save without them, so a run cut short leaves it unscheduled.
extension AppModel {
    // MARK: Opening

    /// Opens a Send later message in Compose; `thread`: its row in Drafts, when opened from
    /// there. It keeps its time. One being sent is waited for, and not opened once it is gone.
    /// Network.
    func openScheduled(_ item: ScheduledItem, listedAs thread: MailThread.ID? = nil) async {
        guard changingScheduled.insert(item.id).inserted else {
            show(Toast(icon: .alert, text: String(localized: "It is being sent now.")))
            return
        }
        defer { changingScheduled.remove(item.id) }
        let account = item.account
        let id = await savedAs(item)
        // Closed and not saved yet: what was written then, not the draft before it.
        if let unsaved = (unsavedComposers + heldDrafts).first(where: { Self.isWriting(id, of: account, in: $0) }) {
            unsavedComposers.removeAll { $0.id == unsaved.id }
            heldDrafts.removeAll { $0.id == unsaved.id }
            present(unsaved)
            await loadSecurity(unsaved)
            return
        }
        // Read and shown in one go: nothing sends it in between.
        let refused = await SendLaterLock.shared.whileHeld { () async -> ScheduledMove? in
            guard let host = self.host else { return .failed(.notFound) }
            do throws(MailError) {
                let read = try await host.call { engine -> (send: ScheduledSend, draft: DraftMessage)? in
                    guard let send = try engine.scheduledSends(accountId: account).first(where: { $0.draftId == id }) else { return nil }
                    return (send: send, draft: try engine.draft(accountId: account, draftId: id))
                }
                guard let read else { return .notListed }
                self.reached(account)
                let row = thread ?? MailThread.ID(account: account, thread: read.draft.threadId)
                await self.openDraft(read.draft, listedAs: row, scheduledFor: Date(milliseconds: read.send.atMs))
                return nil
            } catch {
                guard Self.isDraftGone(error) else { return .failed(error) }
                // Sent or deleted elsewhere.
                await self.engine(for: account) { try $0.cancelScheduled(accountId: account, draftId: id) }
                return .gone
            }
        }
        guard let refused else { return }
        await scheduledChanged(account)
        tell(refused, of: item)
    }

    /// The draft a message is now: one closed a moment ago is waited for, as its last save may
    /// make another.
    private func savedAs(_ item: ScheduledItem) async -> String {
        let id = item.send.draftId
        guard let closing = closingComposers.values.first(where: { Self.isWriting(id, of: item.account, in: $0) }) else { return id }
        while closingComposers.values.contains(where: { $0.id == closing.id }) { try? await clock.sleep(.milliseconds(200)) }
        return closing.draftID ?? id
    }

    private static func isWriting(_ draft: String, of account: Account.ID, in composer: Composer) -> Bool {
        composer.from == account && composer.draftID == draft && composer.scheduledFor != nil
    }

    // MARK: Sending what is due

    /// Sends what an account has due, under `SendLaterLock`; nothing while one of them is being
    /// written: it would go as it was before, and be sent again from Compose. Network.
    func sendDue(_ account: Account.ID) async -> [ScheduledReport] {
        guard !isWritingWhatIsDue(account) else { return [] }
        return await engineWakingNetwork(for: account) { try $0.sendDueWithReport(accountId: account) } ?? []
    }

    /// Whether a message being written, or not saved yet since it closed, is one that goes by
    /// itself by now (or in the minute a call to the server may take).
    private func isWritingWhatIsDue(_ account: Account.ID) -> Bool {
        let soon = clock.now().addingTimeInterval(60)
        let open = [composer].compactMap(\.self) + Array(closingComposers.values)
        return (open + unsavedComposers + heldDrafts + discardingComposers).contains { writing in
            writing.from == account && (writing.isScheduled || writing.leaving != nil) && writing.scheduledFor.map { $0 <= soon } == true
        }
    }

    // MARK: Saving

    /// What a save of a message with a time came to.
    private struct ScheduledSave {
        enum Fate {
            /// It has its time, on the list or `off` it (`Composer.schedule`).
            case kept
            /// It could go again, and its time is over.
            case passed
            /// It had left the list meanwhile: cancelled there, say.
            case gone
        }

        let saved: SavedDraft
        let fate: Fate
    }

    /// Saves the draft of a message with a time, which it keeps. The engine schedules nothing
    /// without a recipient, too large, or that cannot be protected as it asks: such a message
    /// is taken off the list, then saved as a draft like any other, and the first save that can
    /// be scheduled puts it back, if its time is still ahead. Network.
    func saveScheduled(
        _ message: OutgoingMessage, draft id: String, of composer: Composer, account: Account.ID
    ) async -> Result<SavedDraft, MailError> {
        let result = await SendLaterLock.shared.whileHeld { () async -> Result<ScheduledSave, MailError> in
            do throws(MailError) {
                return .success(try await self.saveOnList(message, draft: id, of: composer, account: account))
            } catch {
                return .failure(error)
            }
        }
        if case .success(let save) = result, composer.from == account, composer.scheduledFor != nil, composer.schedule == .listed {
            showWritten(message, as: save.saved.id, was: id, account: account)
        }
        // Also after a failure: it may be off the list by then.
        await scheduledChanged(account)
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let save):
            // From changed while it was saved: the caller deletes this draft.
            guard composer.from == account else { return .success(save.saved) }
            if save.saved.id != id { savedDrafts = savedDrafts.mapValues { $0 == id ? save.saved.id : $0 } }
            if let row = composer.listedAs, row.account == account { savedDrafts[row] = save.saved.id }
            switch save.fate {
            case .kept:
                break
            case .passed, .gone:
                leaveUnscheduled(composer)
            }
            return .success(save.saved)
        }
    }

    /// `saveScheduled` under `SendLaterLock`.
    private func saveOnList(
        _ message: OutgoingMessage, draft id: String, of composer: Composer, account: Account.ID
    ) async throws(MailError) -> ScheduledSave {
        guard let host else { throw .notFound }
        let listed = try await host.call { try $0.scheduledSends(accountId: account).first { $0.draftId == id } }
        var time = listed?.atMs
        if time == nil, composer.schedule == .off, let date = composer.scheduledFor {
            guard date > clock.now() else {
                let saved = try await host.call { try $0.saveDraft(accountId: account, draftId: id, message: message) }
                return ScheduledSave(saved: saved, fate: .passed)
            }
            time = date.milliseconds
        }
        guard let atMs = time else {
            let saved = try await host.call { try $0.saveDraft(accountId: account, draftId: id, message: message) }
            return ScheduledSave(saved: saved, fate: .gone)
        }
        let isListed = listed != nil
        let goesTo = Recipients.addressees(to: message.to, cc: message.cc, bcc: message.bcc)
        // Someone was taken out since this save began: the next one schedules it.
        if goesTo.isSubset(of: composer.addressees) || composer.from != account {
            do throws(MailError) {
                let again = try await host.call { engine -> ScheduledSend in
                    if isListed {
                        return try engine.scheduleAgain(accountId: account, message: message, draftId: id, atMs: atMs)
                    }
                    return try engine.scheduleSend(accountId: account, message: message, draftId: id, atMs: atMs)
                }
                let save = ScheduledSave(saved: SavedDraft(id: again.draftId, messageId: "", threadId: ""), fate: .kept)
                // The old version may be on its way off the list: over before this one is looked at.
                _ = await composer.leaving?.value
                guard composer.from == account else {
                    // From changed meanwhile: this draft is about to be deleted, and must not go before.
                    _ = try? await host.call { try $0.cancelScheduled(accountId: account, draftId: again.draftId) }
                    return save
                }
                // All at once, so whoever is taken out from here on is taken out of this one.
                composer.draftID = again.draftId
                composer.scheduledFor = Date(milliseconds: again.atMs)
                composer.schedule = .listed
                composer.scheduledTo = goesTo
                if composer.dropsSomeone {
                    // Taken out while it was saved, and still in what was just scheduled.
                    _ = try? await cancelListed(again.draftId, of: composer, account: account)
                }
                return save
            } catch {
                guard error.refuses(message) else { throw error }
            }
        }
        // Off first: a save may take the schedule along to the draft it makes, and a run cut
        // short here must leave it unscheduled, not going as it was.
        if isListed { try await cancelListed(id, of: composer, account: account) }
        composer.schedule = .off
        let saved = try await host.call { try $0.saveDraft(accountId: account, draftId: id, message: message) }
        return ScheduledSave(saved: saved, fate: .kept)
    }

    /// Its time is no more: said in Compose, or once it has closed (`tellNotScheduled`).
    private func leaveUnscheduled(_ composer: Composer) {
        guard !composer.isClosed else {
            composer.schedule = .off
            return
        }
        composer.scheduledFor = nil
        composer.schedule = .listed
        // After why Send was refused, when that is what put it back.
        composer.notice = [composer.notice, String(localized: "It is no longer scheduled.")].compactMap(\.self).joined(separator: " ")
    }

    /// Closed and saved as something that does not go by itself: it is only in Drafts, and
    /// that is said.
    func tellNotScheduled(_ composer: Composer) {
        guard composer.isClosed, composer.scheduledFor != nil, composer.schedule == .off, !composer.needsSave else { return }
        composer.scheduledFor = nil
        composer.schedule = .listed
        let subject = Self.quoted(composer.subject)
        show(Toast(icon: .alert, text: String(localized: "\(subject) was not scheduled. It is in Drafts."), duration: Toast.telling))
    }

    /// The Scheduled list says at once what was just written.
    func showWritten(_ message: OutgoingMessage, as id: String, was before: String, account: Account.ID) {
        let known = scheduledPreviews.removeValue(forKey: ScheduledItem.ID(account: account, draft: before))
        scheduledPreviews[ScheduledItem.ID(account: account, draft: id)] = ScheduledPreview(message, before: known)
    }

    // MARK: Off the list

    /// Takes a message off the Send later list until a save puts it back at its time
    /// (`saveScheduled`). Not held up by a save still out, which does the same with what it
    /// lists; nothing due is sent meanwhile, as it is being written (`sendDue`). Why it could
    /// not be, when it could not: it still goes as it was, which Compose says. Disk.
    @discardableResult
    func takeOffList(_ composer: Composer) async -> MailError? {
        if let leaving = composer.leaving { return await leaving.value }
        guard composer.isScheduled, let id = composer.draftID else { return nil }
        let account = composer.from
        composer.schedule = .off
        let leaving = Task { () async -> MailError? in
            defer { composer.leaving = nil }
            do throws(MailError) {
                let wasListed = try await self.cancelListed(id, of: composer, account: account)
                if !wasListed, !composer.isSaving {
                    // It had left the list already: the next save finds that out, and does not
                    // put it back.
                    composer.schedule = .listed
                    composer.scheduledTo = []
                }
                return nil
            } catch {
                return error
            }
        }
        composer.leaving = leaving
        let refused = await leaving.value
        await scheduledChanged(account)
        return refused
    }

    /// Whether it was on the list. Disk.
    @discardableResult
    private func cancelListed(_ id: String, of composer: Composer, account: Account.ID) async throws(MailError) -> Bool {
        guard let host else { throw .notFound }
        do throws(MailError) {
            let wasListed = try await host.call { engine -> Bool in
                guard try engine.scheduledSends(accountId: account).contains(where: { $0.draftId == id }) else { return false }
                try engine.cancelScheduled(accountId: account, draftId: id)
                return true
            }
            if wasListed { composer.schedule = .off }
            return wasListed
        } catch {
            composer.schedule = .stuck
            throw error
        }
    }

    /// Send took a message off the list and the engine then refused it: it goes back at its
    /// time, as it is written now. Network.
    func putBack(_ composer: Composer, at time: Date?) async {
        guard let time else { return }
        composer.scheduledFor = time
        composer.schedule = .off
        composer.savedEdits = composer.edits - 1
        await saveDraft(composer)
    }

    /// Send, or Send later, stopped the save that was to come and then sent nothing: a message
    /// still scheduled is not to go as it was before. Network.
    func saveStillScheduled(_ composer: Composer) async {
        guard composer.scheduledFor != nil else { return }
        await saveDraft(composer)
    }

    /// Takes a composer's draft off the Send later list for good: it is sent now, or written
    /// from another account. False when it could not be (said): it is still there. Disk.
    func unschedule(_ composer: Composer) async -> Bool {
        _ = await composer.leaving?.value
        if composer.isScheduled, let id = composer.draftID {
            let account = composer.from
            let isOff = await SendLaterLock.shared.whileHeld {
                await self.engine(for: account, report: true) { engine -> Bool in
                    try engine.cancelScheduled(accountId: account, draftId: id)
                    return true
                }
            }
            guard isOff == true else { return false }
            await scheduledChanged(account)
        }
        composer.scheduledFor = nil
        composer.schedule = .listed
        return true
    }

    /// Deletes a draft, off the Send later list first when it is `scheduled`. Network.
    func deleteDraft(_ id: String, of account: Account.ID, scheduled: Bool) async {
        guard scheduled else {
            await engine(for: account) { try $0.deleteDraft(accountId: account, draftId: id) }
            return
        }
        _ = await SendLaterLock.shared.whileHeld {
            await self.engine(for: account) { engine in
                try engine.cancelScheduled(accountId: account, draftId: id)
                try engine.deleteDraft(accountId: account, draftId: id)
            }
        }
        await scheduledChanged(account)
    }
}

nonisolated extension MailEngine {
    /// Saves a scheduled message again, for `atMs`. On some servers a save makes another draft:
    /// the one before is then taken off the list in the same step, so one message is never
    /// listed, and sent, twice. Network.
    func scheduleAgain(accountId: String, message: OutgoingMessage, draftId: String, atMs: Int64) throws -> ScheduledSend {
        let again = try scheduleSend(accountId: accountId, message: message, draftId: draftId, atMs: atMs)
        guard again.draftId != draftId else { return again }
        do {
            try cancelScheduled(accountId: accountId, draftId: draftId)
        } catch {
            // Rather one time, the old one, than two.
            try? cancelScheduled(accountId: accountId, draftId: again.draftId)
            throw error
        }
        return again
    }
}

nonisolated extension MailError {
    /// It cannot be protected as it asks, or that cannot be told: its keys cannot be read.
    var isAboutProtection: Bool {
        switch self {
        case .protection, .keychain: true
        default: false
        }
    }
}

private nonisolated extension MailError {
    /// The message itself was not taken: no recipient, too large, or it cannot be protected as
    /// it asks (its key cannot be read, say). Nothing was saved.
    func refuses(_ message: OutgoingMessage) -> Bool {
        switch self {
        case .invalid, .protection: true
        case .keychain: message.protection != nil
        default: false
        }
    }
}
