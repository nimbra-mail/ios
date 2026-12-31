import Foundation
import NimbraCore

/// Closed messages that could not be saved to Drafts. Offline, one is kept on this iPhone, said
/// once, and saved when Nimbra can. For any other reason it comes back to be fixed, once: closed
/// again without being saved it is kept the same way, never reopened over and over. All of them
/// are on disk too (`HeldDraftStore`) until saved, sent or discarded, so none is lost when
/// Nimbra closes; one that still cannot be saved comes back once a launch.
///
/// The message being written is written down there too, whenever Nimbra leaves the front and
/// when a save of it is refused: iOS may close Nimbra at any time after. The next launch holds
/// it like the others, and offers once to open it.
extension AppModel {
    /// A closed message whose save failed: what becomes of it.
    func keepUnsaved(_ composer: Composer) async {
        guard let error = composer.saveRefused, isUnsaved(composer), composer.isClosed else { return }
        // Turning the account off keeps it itself (`putAwayComposers`); a removed one has no Drafts.
        guard !switchingAccounts.contains(composer.from), accounts.contains(where: { $0.id == composer.from }) else { return }
        composer.notice = Self.draftNotSaved(error)
        let isKept = await keepOnDisk(composer)
        // Opened again, or saved, while it was written down.
        guard isUnsaved(composer), composer.isClosed else { return }
        if composer.hasComeBack || (error == .offline && isKept) {
            hold(composer, why: error, isKept: isKept)
            return
        }
        composer.hasComeBack = true
        if !unsavedComposers.contains(where: { $0.id == composer.id }) { unsavedComposers.append(composer) }
        if self.composer != nil || showsSettings {
            alert = .failed(Self.draftNotSaved(error))
            return
        }
        // Its sheet is still closing: another one opens only once it has.
        try? await clock.sleep(Self.sheetCloses)
        showUnsaved()
    }

    /// Keeps it until it can be saved, and says so once, with Undo to go on writing it.
    private func hold(_ composer: Composer, why error: MailError, isKept: Bool) {
        unsavedComposers.removeAll { $0.id == composer.id }
        guard !heldDrafts.contains(where: { $0.id == composer.id }) else { return }
        heldDrafts.append(composer)
        let text = if error == .offline, isKept {
            String(localized: "You’re offline. Your draft is kept on this iPhone and saved to Drafts when you’re back.")
        } else {
            Self.draftNotSaved(error) + (isKept ? " " + Self.whereNow(inDrafts: false) : "")
        }
        show(Toast(icon: error == .offline ? .wifiOff : .alert, text: text, duration: Toast.telling), undo: {
            // Saved meanwhile, it opens from Drafts.
            guard self.isHeld(composer) else { return }
            self.heldDrafts.removeAll { $0.id == composer.id }
            self.present(composer)
            await self.loadSecurity(composer)
        })
    }

    private func isUnsaved(_ composer: Composer) -> Bool { composer.needsSave }

    /// Saves what is held of an account, as each asks to be. Offline, they stay for the next
    /// time. Refused for another reason, one comes back once, unless `inBackground`. Network.
    func saveHeldDrafts(of account: Account.ID, inBackground: Bool) async {
        for composer in heldDrafts where composer.from == account {
            guard isHeld(composer), !composer.isSaving, !switchingAccounts.contains(account) else { continue }
            await saveDraft(composer)
            guard isUnsaved(composer) else {
                tellNotScheduled(composer)
                await refreshDrafts(account)
                continue
            }
            // Opened or put away with its account meanwhile.
            guard isHeld(composer) else { continue }
            if composer.saveRefused == .offline {
                return
            } else if !inBackground, !composer.hasComeBack {
                heldDrafts.removeAll { $0.id == composer.id }
                await keepUnsaved(composer)
            }
        }
    }

    /// Back online: what is held is saved now rather than at the next look. Network.
    func saveHeldDrafts() async {
        for account in accounts.map(\.id) { await saveHeldDrafts(of: account, inBackground: false) }
    }

    private func isHeld(_ composer: Composer) -> Bool { heldDrafts.contains { $0.id == composer.id } }

    // MARK: On disk

    /// Writes it down as it is now. Whether it is kept. Disk.
    @discardableResult
    private func keepOnDisk(_ composer: Composer) async -> Bool {
        await startKeeping(composer).value
    }

    /// `keepOnDisk`, begun at once, for a caller that does not wait. Disk.
    @discardableResult
    func startKeeping(_ composer: Composer) -> Task<Bool, Never> {
        let id = composer.heldAs ?? UUID()
        composer.heldAs = id
        let (store, draft, before) = (heldDraftStore, HeldDraft(composer, id: id), composer.keeping)
        let edits = composer.edits
        // After the one before it: the last written is the last asked.
        let keeping = Task.detached {
            _ = await before?.value
            return store.keep(draft)
        }
        composer.keeping = keeping
        composer.keptEdits = edits
        composer.keptAt = clock.now()
        return Task {
            let isKept = await keeping.value
            if !isKept, composer.keptEdits == edits { composer.keptEdits = nil }
            // Saved, sent or discarded meanwhile: nothing of it stays.
            if composer.heldAs != id { store.remove(id) }
            return isKept
        }
    }

    /// It was saved, sent or discarded: nothing of it stays on disk.
    func forgetHeld(_ composer: Composer) {
        heldDrafts.removeAll { $0.id == composer.id }
        composer.hasComeBack = false
        guard let id = composer.heldAs else { return }
        composer.heldAs = nil
        composer.keptEdits = nil
        composer.keptAt = nil
        heldDraftStore.remove(id)
    }

    // MARK: Still being written

    /// The least time between two writings of an open message whose saves are refused.
    static let keepInterval: Duration = .seconds(5)

    /// Nimbra leaves the front: what is being written, or closing and not saved yet, is written
    /// down as it is now. Disk.
    func keepOpenMessages() async {
        for composer in [composer].compactMap(\.self) + Array(closingComposers.values) { await keepAsWritten(composer) }
    }

    /// Then its draft is saved too, while iOS still gives the app time. Network.
    func saveOpenMessage() async {
        guard let composer, composer.needsSave else { return }
        draftSaves.removeValue(forKey: composer.id)?.cancel()
        await saveDraft(composer)
        while composer.isSaving { try? await clock.sleep(.milliseconds(200)) }
    }

    /// After a save of the open message: refused, it is written down, and so is one with an older
    /// copy there and more to save. At most every `keepInterval`. Emptied, its copy goes at once.
    func keepAfterSave(_ composer: Composer) {
        guard isOpen(composer) else { return }
        guard composer.needsSave else { return forgetIfSaved(composer) }
        guard composer.saveRefused != nil || composer.heldAs != nil else { return }
        Task {
            if let last = composer.keptAt {
                let wait = Self.keepInterval - .seconds(clock.now().timeIntervalSince(last))
                if wait > .zero { try? await clock.sleep(wait) }
            }
            // Sent, closed or discarded meanwhile.
            guard isOpen(composer) else { return }
            await keepAsWritten(composer)
        }
    }

    /// Writes down what is still to be saved, unless it is there already; with nothing left to
    /// save, takes it away. Disk.
    private func keepAsWritten(_ composer: Composer) async {
        guard composer.needsSave else { return forgetIfSaved(composer) }
        // Being written now, say: over before iOS may stop Nimbra, and again if it failed.
        if composer.heldAs != nil, composer.keptEdits == composer.edits, await composer.keeping?.value == true { return }
        // Sent, saved or discarded while that was waited for: never written down again.
        guard isOpen(composer) || closingComposers.values.contains(where: { $0.id == composer.id }) else { return }
        guard composer.needsSave else { return forgetIfSaved(composer) }
        guard accounts.contains(where: { $0.id == composer.from }) else { return }
        await keepOnDisk(composer)
    }

    /// Nothing of it is to be saved any more (emptied, say): nothing of it stays on disk.
    func forgetIfSaved(_ composer: Composer) {
        if composer.heldAs != nil, !composer.needsSave { forgetHeld(composer) }
    }

    private func isOpen(_ composer: Composer) -> Bool { self.composer?.id == composer.id }

    /// Offers to open the message an earlier run was still writing, once, unless something else
    /// is being written or Settings hides it: it is saved to Drafts like any other held.
    func offerKept() {
        keptOpen.removeAll { !isHeld($0) }
        guard phase == .signedIn, composer == nil, !showsSettings, let kept = keptOpen.first else { return }
        keptOpen.removeFirst()
        kept.isOffered = true
        show(Toast(icon: .draft, text: String(localized: "Your unsent message was kept."), duration: Toast.telling), open: {
            await self.openKept(kept)
        })
    }

    private func openKept(_ kept: Composer) async {
        // It came back by itself meanwhile, and may be deleted since; or its account is gone.
        guard kept.isOffered, accounts.contains(where: { $0.id == kept.from }) else { return }
        kept.isOffered = false
        if !isHeld(kept), let time = kept.scheduledFor, let draft = kept.draftID {
            // Saved meanwhile, it may go by itself, or be gone already.
            let send = ScheduledSend(draftId: draft, atMs: time.milliseconds, subject: kept.subject)
            return await openScheduled(ScheduledItem(account: kept.from, send: send))
        }
        // Opened from Drafts meanwhile.
        if let draft = kept.draftID, composer?.draftID == draft { return }
        heldDrafts.removeAll { $0.id == kept.id }
        unsavedComposers.removeAll { $0.id == kept.id }
        present(kept)
        await loadSecurity(kept)
    }

    // MARK: From earlier runs

    /// What earlier runs kept, held again for the accounts on this iPhone (one turned off keeps
    /// its own until it is on), and removed for the ones that are not. Again until all of it
    /// could be read: a locked iPhone cannot. Disk.
    func restoreHeldDrafts() async {
        // No account at all: they could not be listed, which says nothing of these.
        guard !areHeldDraftsRestored, !allAccounts.isEmpty else { return }
        let (store, launch) = (heldDraftStore, launchedAt)
        let read = await Task.detached {
            store.removeLeftovers(before: launch)
            return store.load()
        }.value
        guard !areHeldDraftsRestored else { return }
        areHeldDraftsRestored = read.isWhole
        let known = Set((heldDrafts + unsavedComposers + Array(closingComposers.values) + [composer].compactMap(\.self)).compactMap(\.heldAs))
        // One saved, sent or discarded while they were read is not there any more.
        for draft in read.drafts where !known.contains(draft.id) && store.isKept(draft.id) {
            guard let account = account(draft.account) else {
                store.remove(draft.id)
                continue
            }
            guard !account.isOff else { continue }
            let composer = draft.composer(alias: account.alias(draft.alias))
            heldDrafts.append(composer)
            if draft.wasOpen == true { keptOpen.append(composer) }
        }
    }

    /// The account was removed: nothing kept of its unsaved messages stays.
    func forgetHeldDrafts(of account: Account.ID) {
        for composer in heldDrafts + unsavedComposers where composer.from == account { forgetHeld(composer) }
        unsavedComposers.removeAll { $0.from == account }
        let store = heldDraftStore
        for draft in store.load().drafts where draft.account == account { store.remove(draft.id) }
    }
}
