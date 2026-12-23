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
        guard await putAwayComposer(from: id) else { return false }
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
        opened = opened.filter { $0.key.account != id }
        savedDrafts = savedDrafts.filter { $0.key.account != id }
        mailboxes[id] = nil
        sharedFolders[id] = nil
        unread[id] = nil
        totals[id] = nil
        snoozedThreads[id] = nil
        snoozes[id] = nil
        blockedSenders[id] = nil
        waitingMessages[id] = nil
        queuedChanges[id] = nil
        scheduledSends[id] = nil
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
        notificationStore.forget(id)
    }

    /// The accounts turned on changed: every list, count, notification and push follows.
    private func accountsSwitched() async {
        await reloadAccounts()
        spaceChanged()
        // The Space shown has no account on any more: the Space of the account now shown.
        if isInEmptySpace, let accountID { await showSpace(of: accountID) }
        await showInbox()
        await notificationPreferencesChanged()
    }

    /// Saves and closes a message being written from the account. False when it could not be
    /// saved: it stays open, so nothing written is lost.
    private func putAwayComposer(from id: Account.ID) async -> Bool {
        guard let composer, composer.from == id else { return true }
        guard !composer.isSending else {
            alert = .invalid(Self.stillSending)
            return false
        }
        if composer.isDirty, composer.hasContent { await saveDraft(composer) }
        while composer.isSaving { try? await clock.sleep(.milliseconds(200)) }
        guard !composer.isDirty || !composer.hasContent else {
            alert = isOffline ? .offline : .failed(String(localized: "Something went wrong. Try again."))
            return false
        }
        close(composer)
        return true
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
