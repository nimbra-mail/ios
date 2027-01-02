import Foundation
import NimbraCore

/// Turning an account off and on (Settings › an account), as on the Mac. Off, Nimbra stops
/// checking it and leaves it out of the inboxes, search, From, the badge and notifications;
/// its sign-in, its mail kept here and its settings stay. The engine refuses every call that
/// opens it, so only `allAccounts` has it. At least one account stays on.
extension AppModel {
    /// Whether the account can be turned off: another one stays on.
    func canTurnOff(_ id: Account.ID) -> Bool {
        accounts.contains { $0.id != id }
    }

    /// Turns an account off. Refused, with why in the alert, for the last one on and while a
    /// message from it is being sent. What is being written from it is saved to its Drafts
    /// first. Whether it was turned off.
    @discardableResult
    func turnAccountOff(_ id: Account.ID) async -> Bool {
        guard let host, accounts.contains(where: { $0.id == id }), !switchingAccounts.contains(id) else { return false }
        guard canTurnOff(id) else {
            alert = .invalid(Self.lastAccountOn)
            return false
        }
        // In its undo time or being handed over: the engine hears of it only once it is out.
        guard !outbox.contains(where: { $0.account == id }) else {
            alert = .invalid(Self.stillSending)
            return false
        }
        switchingAccounts.insert(id)
        defer { switchingAccounts.remove(id) }
        guard await putAwayComposers(from: id) else { return false }
        let turned: Bool
        do throws(MailError) {
            turned = try await host.call { try $0.turnAccountOff(accountId: id) }
        } catch {
            if case .invalid = error { alert = .invalid(Self.stillSending) } else { handle(error, account: id, report: true) }
            return false
        }
        guard turned else {
            alert = .invalid(Self.lastAccountOn)
            await reloadAccounts()
            return false
        }
        forgetMail(of: id)
        await withdrawEveryNotification(of: id)
        await accountsSwitched()
        return true
    }

    /// Turns an account on again: listed, brought up to date and notifying as before.
    func turnAccountOn(_ id: Account.ID) async {
        guard account(id)?.isOff == true, !switchingAccounts.contains(id) else { return }
        switchingAccounts.insert(id)
        defer { switchingAccounts.remove(id) }
        guard await engine(for: id, report: true, work: { try $0.turnAccountOn(accountId: id) }) != nil else { return }
        await accountsSwitched()
        await refresh(ListingKey(account: id, mailbox: .inbox))
        await updateBadge()
    }

    /// Drops what is shown and kept in memory of an account's mail: it was turned off or
    /// removed. What it keeps on disk is the engine's.
    func forgetMail(of id: Account.ID) {
        listings = listings.filter { $0.key.account != id }
        forgetSenderGroups { $0.isEveryAccount || $0.account == id }
        allInboxesParts[id] = nil
        opened = opened.filter { $0.key.account != id }
        savedDrafts = savedDrafts.filter { $0.key.account != id }
        mailboxes[id] = nil
        sharedFolders[id] = nil
        labelsKeepingMail[id] = nil
        unread[id] = nil
        totals[id] = nil
        snoozedThreads[id] = nil
        snoozes[id] = nil
        blockedSenders[id] = nil
        filters[id] = nil
        unreadableFilters.remove(id)
        sweptFilters.remove(id)
        waitingMessages[id] = nil
        queuedChanges[id] = nil
        scheduledSends[id] = nil
        scheduledPreviews = scheduledPreviews.filter { $0.key.account != id }
        accountKeys[id] = nil
        keysRefused[id] = nil
        inboxCurrentSince[id] = nil
        filesWanted[id] = nil
        filesAsking.removeValue(forKey: id)?.cancel()
        // What it left unsent, and the addresses in its mail, are looked at again if it
        // comes back.
        pickedUp.remove(id)
        contactsLearnt.remove(id)
        if searchAccount == id { searchAccount = nil }
        if notifiedThread?.id.account == id { notifiedThread = nil }
        // MARK: Notifications
        forgetHeldSends(id)
        notificationStore.forget(id)
    }

    /// The accounts turned on changed: every list, count, notification and push follows.
    private func accountsSwitched() async {
        await reloadAccounts()
        // One on again may have a message kept from before it was off.
        areHeldDraftsRestored = false
        await restoreHeldDrafts()
        spaceChanged()
        // The Space shown has no account on any more: the Space of the account now shown.
        if isInEmptySpace, let accountID { await showSpace(of: accountID) }
        // MARK: Widgets: an account off is out of them.
        await updateWidgets()
        await showInbox()
        await notificationPreferencesChanged()
    }

    /// Saves and closes what is being written from the account, before the engine refuses its
    /// saves; one closed a moment ago finishes its save too. False, with why in the alert,
    /// while a message of the account is being sent, or when one could not be saved: an open
    /// one stays open, a closed one comes back once Settings closes. Network.
    private func putAwayComposers(from id: Account.ID) async -> Bool {
        // Not saved the last time it was turned off: tried again.
        let again = (unsavedComposers + heldDrafts).filter { $0.from == id }
        unsavedComposers.removeAll { $0.from == id }
        heldDrafts.removeAll { $0.from == id }
        for composer in again { close(composer) }

        var closed: [Composer.ID: Composer] = [:]
        while true {
            let shown = composer?.from == id ? composer : nil
            guard shown?.isSending != true, !outbox.contains(where: { $0.account == id }) else {
                unsavedComposers += closed.values.filter { $0.needsSave && !$0.isSaving }
                alert = .invalid(Self.stillSending)
                return false
            }
            let closing = closingComposers.values.filter { $0.from == id }
            for composer in closing { closed[composer.id] = composer }
            if !closing.isEmpty || shown?.isSaving == true {
                try? await clock.sleep(.milliseconds(200))
                continue
            }
            let unsaved = closed.values.filter { $0.from == id && $0.needsSave }
            guard unsaved.isEmpty else {
                unsavedComposers += unsaved
                alert = unsaved.first?.saveRefused ?? notSaved
                return false
            }
            guard let open = shown else { return true }
            guard open.needsSave else {
                // Nothing waits between this look and its closing, so nothing typed falls
                // between.
                draftSaves.removeValue(forKey: open.id)?.cancel()
                open.isClosed = true
                forgetIfSaved(open)
                composer = nil
                tellNotScheduled(open)
                return true
            }
            let saved = open.savedEdits
            await saveDraft(open)
            // Typed in while it was saving: saved again. Not saved at all: it stays open.
            if open.isDirty, open.savedEdits == saved, !open.isSaving {
                alert = open.saveRefused ?? notSaved
                return false
            }
        }
    }

    private var notSaved: MailError {
        isOffline ? .offline : .failed(String(localized: "Something went wrong. Try again."))
    }

    /// Takes away every notification of the account, shown or scheduled.
    private func withdrawEveryNotification(of id: Account.ID) async {
        let shown = await notifier.delivered().filter { MailNotification.parse($0.id)?.account == id }.map(\.identifier)
        let scheduled = await notifier.pendingIDs().filter { MailNotification.parse($0)?.account == id }
        guard !shown.isEmpty || !scheduled.isEmpty else { return }
        notifier.withdraw(pending: scheduled, delivered: shown)
    }

    static var lastAccountOn: String { String(localized: "At least one account stays on") }
    static var stillSending: String {
        String(localized: "A message from this account is still being sent. Turn it off again in a moment.")
    }
}
