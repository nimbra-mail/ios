import Foundation
import NimbraCore

/// Closed messages that could not be saved to Drafts. Offline, one is kept on this iPhone, said
/// once, and saved when Nimbra can. For any other reason it comes back to be fixed, once: closed
/// again without being saved it is kept the same way, never reopened over and over. All of them
/// are on disk too (`HeldDraftStore`) until saved, sent or discarded, so none is lost when
/// Nimbra closes; one that still cannot be saved comes back once a launch.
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
    private func keepOnDisk(_ composer: Composer) async -> Bool {
        let id = composer.heldAs ?? UUID()
        composer.heldAs = id
        let (store, draft) = (heldDraftStore, HeldDraft(composer, id: id))
        let isKept = await Task.detached { store.keep(draft) }.value
        // Saved, sent or discarded meanwhile: nothing of it stays.
        if composer.heldAs != id { store.remove(id) }
        return isKept
    }

    /// It was saved, sent or discarded: nothing of it stays on disk.
    func forgetHeld(_ composer: Composer) {
        heldDrafts.removeAll { $0.id == composer.id }
        composer.hasComeBack = false
        guard let id = composer.heldAs else { return }
        composer.heldAs = nil
        heldDraftStore.remove(id)
    }

    /// What earlier runs kept, held again for the accounts on this iPhone (one turned off keeps
    /// its own until it is on), and removed for the ones that are not. Again until all of it
    /// could be read: a locked iPhone cannot. Disk.
    func restoreHeldDrafts() async {
        // No account at all: they could not be listed, which says nothing of these.
        guard !areHeldDraftsRestored, !allAccounts.isEmpty else { return }
        let store = heldDraftStore
        let read = await Task.detached { store.load() }.value
        guard !areHeldDraftsRestored else { return }
        areHeldDraftsRestored = read.isWhole
        let known = Set((heldDrafts + unsavedComposers + Array(closingComposers.values) + [composer].compactMap(\.self)).compactMap(\.heldAs))
        for draft in read.drafts where !known.contains(draft.id) {
            guard let account = account(draft.account) else {
                store.remove(draft.id)
                continue
            }
            guard !account.isOff else { continue }
            heldDrafts.append(draft.composer(alias: account.alias(draft.alias)))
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
