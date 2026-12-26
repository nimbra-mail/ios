import Foundation
import NimbraCore

/// Writing a message that is on the Send later list. The engine's list names a draft and its
/// time, and knows nothing of a composer: so while one is written it is never sent behind the
/// person writing it, each save keeps its time (also when the save makes another draft, as on
/// an IMAP account), and Send, Delete draft and another From take it off the list first. One
/// message is then on the list once, or not at all.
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
            writing.from == account && writing.scheduledFor.map { $0 <= soon } == true
        }
    }

    // MARK: Saving

    /// What a save of a scheduled draft came to: the draft it is now, and its time (nil: it is
    /// not on the list any more).
    private nonisolated struct ScheduledSave: Sendable {
        let saved: SavedDraft
        let atMs: Int64?
    }

    /// Saves the draft of a scheduled message, which keeps its time. The engine schedules
    /// nothing without a recipient, or that cannot be protected as it asks: while it is written
    /// such a save waits for the next change; closed so, it is saved as a draft like any other,
    /// off the list, and that is said. Network.
    func saveScheduled(
        _ message: OutgoingMessage, draft id: String, of composer: Composer, account: Account.ID
    ) async -> Result<SavedDraft, MailError> {
        let isClosed = composer.isClosed
        let result = await SendLaterLock.shared.whileHeld { () async -> Result<ScheduledSave, MailError> in
            guard let host = self.host else { return .failure(.notFound) }
            do throws(MailError) {
                return .success(try await host.call { engine -> ScheduledSave in
                    guard let listed = try engine.scheduledSends(accountId: account).first(where: { $0.draftId == id }) else {
                        return ScheduledSave(saved: try engine.saveDraft(accountId: account, draftId: id, message: message), atMs: nil)
                    }
                    do {
                        let again = try engine.scheduleAgain(accountId: account, message: message, draftId: id, atMs: listed.atMs)
                        return ScheduledSave(saved: SavedDraft(id: again.draftId, messageId: "", threadId: ""), atMs: again.atMs)
                    } catch let error as NimbraError where isClosed && error.refusesMessage {
                        let saved = try engine.saveDraft(accountId: account, draftId: id, message: message)
                        try engine.cancelScheduled(accountId: account, draftId: id)
                        return ScheduledSave(saved: saved, atMs: nil)
                    }
                })
            } catch {
                return .failure(error)
            }
        }
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let save):
            showWritten(message, as: save.saved.id, was: id, account: account)
            await scheduledChanged(account)
            // From changed while it was saved: the caller deletes this draft.
            guard composer.from == account else { return .success(save.saved) }
            composer.scheduledFor = save.atMs.map(Date.init(milliseconds:))
            if save.saved.id != id { savedDrafts = savedDrafts.mapValues { $0 == id ? save.saved.id : $0 } }
            if let row = composer.listedAs, row.account == account { savedDrafts[row] = save.saved.id }
            if save.atMs == nil {
                if isClosed {
                    let subject = Self.quoted(message.subject)
                    show(Toast(
                        icon: .alert, text: String(localized: "\(subject) was not scheduled. It is in Drafts."), duration: Toast.telling
                    ))
                } else {
                    composer.notice = String(localized: "It is no longer scheduled.")
                }
            }
            return .success(save.saved)
        }
    }

    /// The Scheduled list says at once what was just written.
    func showWritten(_ message: OutgoingMessage, as id: String, was before: String, account: Account.ID) {
        let known = scheduledPreviews.removeValue(forKey: ScheduledItem.ID(account: account, draft: before))
        scheduledPreviews[ScheduledItem.ID(account: account, draft: id)] = ScheduledPreview(message, before: known)
    }

    // MARK: Off the list

    /// Takes a composer's draft off the Send later list: it is sent now, deleted, or written
    /// from another account. False when it could not be (said): it is still there. Disk.
    func unschedule(_ composer: Composer) async -> Bool {
        guard composer.scheduledFor != nil, let id = composer.draftID else { return true }
        let account = composer.from
        let isOff = await SendLaterLock.shared.whileHeld {
            await self.engine(for: account, report: true) { engine -> Bool in
                try engine.cancelScheduled(accountId: account, draftId: id)
                return true
            }
        }
        guard isOff == true else { return false }
        composer.scheduledFor = nil
        await scheduledChanged(account)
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

private nonisolated extension NimbraError {
    /// The message itself was not taken: no recipient, too large, or it cannot be protected as
    /// it asks. Nothing was saved.
    var refusesMessage: Bool {
        switch self {
        case .Invalid, .Protection: true
        default: false
        }
    }
}
