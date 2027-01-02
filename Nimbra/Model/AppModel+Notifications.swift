import Foundation
import NimbraCore

/// A thread a tapped notification opens.
nonisolated struct NotifiedThread: Identifiable, Hashable, Sendable {
    let id: MailThread.ID
}

/// Notifications, as the Mac gives them (`notify.rs`, `mailbox.rs`), on iOS's terms:
///
/// - **New mail** from `check_for_changes`: the engine names the first few new threads and
///   counts the rest, and leaves out blocked senders. Shown in front too (as on the Mac),
///   and from the background refresh.
/// - **Snoozes and reminders** come back with an exact local notification scheduled for
///   their time, kept in step with the snoozes; `wake_due` brings the thread back when the
///   app next runs.
/// - **Done** and **Mark as read** on a thread's notification, without opening the app.
/// - **The badge**: the engine's count (0 when the badge is off in Preferences).
///
/// Permission is asked at the first new mail (16 · Ask, then the system's prompt), never
/// at launch. Settings reads `notificationPermission` and the per-account switches
/// (`notifies`, `setNotifies`), and calls `notificationPreferencesChanged()` after it
/// changes Preferences.
extension AppModel {
    // MARK: Permission

    /// Reads again whether iOS lets Nimbra notify, and the sound chosen.
    func loadNotificationSettings() async {
        notificationSoundOption = NotificationSoundOption.from(savedName: notificationStore.soundName)
        notificationPermission = await notifier.permission()
    }

    /// "Turn on notifications" (16 · Ask, or Settings): the system's prompt. Allowed, the
    /// badge and the snoozes' returns follow at once.
    func turnOnNotifications() async {
        isAskingForNotifications = false
        notificationStore.asked = true
        _ = await notifier.requestPermission()
        notificationPermission = await notifier.permission()
        await notificationPreferencesChanged()
        // MARK: Push
        await startPush()
    }

    /// "Not now": 16 · Ask does not come back by itself; Settings can still turn them on.
    func notNowNotifications() {
        isAskingForNotifications = false
        notificationStore.asked = true
    }

    /// Whether an account's new mail and snoozes notify (its switch in Settings).
    func notifies(_ account: Account.ID) -> Bool {
        !notificationsMuted.contains(account)
    }

    /// Settings › Notifications › Notification sound: kept, then the snoozes' returns and
    /// the push snapshot (what the extension plays) follow it.
    func setNotificationSound(_ option: NotificationSoundOption) async {
        notificationSoundOption = option
        notificationStore.soundName = option.rawValue
        await notificationPreferencesChanged()
    }

    /// An account's switch, kept by the engine: shown at once, put back when it is refused
    /// (the alert says why).
    func setNotifies(_ on: Bool, for account: Account.ID) async {
        guard let index = allAccounts.firstIndex(where: { $0.id == account }), allAccounts[index].isMuted == on else { return }
        allAccounts[index].isMuted = !on
        guard await engine(for: account, report: true, work: { try $0.muteAccount(accountId: account, muted: !on) }) != nil else {
            if let index = allAccounts.firstIndex(where: { $0.id == account }) { allAccounts[index].isMuted = on }
            return
        }
        // MARK: Widgets: out of them, or back.
        await updateWidgets()
        await scheduleSnoozeReturns()
        // MARK: Push: on, the account is pushed; off, its push stops.
        await syncPush()
    }

    /// Hands the engine, once, the switches an earlier version kept on this iPhone alone,
    /// so an account muted there stays muted; then they are gone from here. When the engine
    /// could not take them all, they stay for the next time.
    func moveMutedAccounts() async {
        guard let muted = notificationStore.mutedBeforeEngine else { return }
        let moved: Void? = await engine { engine in
            let here = Set(engine.accounts().map(\.id))
            for account in muted where here.contains(account) {
                try engine.muteAccount(accountId: account, muted: true)
            }
        }
        if moved != nil { notificationStore.mutedBeforeEngine = nil }
    }

    /// Preferences changed (notifications, their sound, the badge): the badge and the
    /// scheduled returns follow them.
    /// `renewingPush`: accounts whose push is registered again (Notify about changed).
    func notificationPreferencesChanged(renewingPush: Set<Account.ID> = []) async {
        await updateBadge()
        await scheduleSnoozeReturns()
        // MARK: Push: notifications off stops every account's push.
        await syncPush(renewing: renewingPush)
    }

    // MARK: New mail

    /// Asks every account's server (or `only` those) what is new since the last look and
    /// notifies about it. `canAsk`: in front, the first new mail brings up 16 · Ask when
    /// Nimbra never asked. Network.
    @discardableResult
    func checkForNewMail(canAsk: Bool, only: Set<Account.ID>? = nil, waitForGate: Duration? = nil) async -> Bool {
        guard !accounts.isEmpty else { return true }
        guard let preferences = await engine(work: { $0.preferences() }) else { return false }
        let ids = accounts.map(\.id).filter { only?.contains($0) ?? true }
        // A slow connection must not consume the time another account has to notify.
        let checked = await withTaskGroup(of: Bool.self) { group in
            for account in ids {
                group.addTask { await self.checkInTurn(account, preferences: preferences, canAsk: canAsk, waitForGate: waitForGate) }
            }
            var all = true
            for await one in group where !one { all = false }
            return all
        }
        guard !Task.isCancelled else { return false }
        await showOverduePushMail(preferences)
        return checked && !Task.isCancelled
    }

    /// One account's check, once the one already running for it is done, so it starts from
    /// the cursor that one left. False when its turn did not come (cancelled, or `waitForGate`
    /// passed).
    private func checkInTurn(_ account: Account.ID, preferences: Preferences, canAsk: Bool, waitForGate: Duration?) async -> Bool {
        let gate = mailCheckGates[account] ?? MailCheckGate()
        mailCheckGates[account] = gate
        if gate.isHeld { PushLog.logger.notice("check: waiting for current account check") }
        let acquired = await gate.acquire(within: waitForGate)
        if acquired {
            if accounts.contains(where: { $0.id == account }) {
                await checkForNewMail(in: account, preferences: preferences, canAsk: canAsk)
            }
            gate.release()
        }
        if !gate.isHeld, mailCheckGates[account] === gate { mailCheckGates.removeValue(forKey: account) }
        return acquired
    }

    /// Each account owns its own cursor. The checks may run side by side, while the
    /// notification state and cursor changes stay on the main actor.
    private func checkForNewMail(in account: Account.ID, preferences: Preferences, canAsk: Bool) async {
        guard !Task.isCancelled else { return }
        let store = notificationStore
        let cursor = store.cursor(account)
        guard let result = await checkForChanges(account, cursor: cursor) else {
            PushLog.logger.notice("check: an account failed")
            return
        }
        // The blocking engine call can finish after its task was cancelled. Complete
        // this result while the app still has time, rather than losing its cursor.
        guard accounts.contains(where: { $0.id == account }) else { return }
        reached(account)
        var notificationResult = result
        var notes = MailNotification.newMail(notificationResult, account: account, muted: isQuiet(account), sound: preferences.notificationSound, soundName: notificationStore.soundName)
        // MARK: Push: a live Microsoft push shows this account's new inbox mail itself;
        // what was filed in its own folders (Notify about: All folders) is the app's to show.
        if pushShows(account), !notes.isEmpty {
            let (inbox, elsewhere) = MailNotification.split(result)
            holdForPush(inbox, account: account)
            notificationResult = elsewhere
            notificationResult.newUnreadInbox = []
            notes = MailNotification.newMail(notificationResult, account: account, muted: isQuiet(account), sound: preferences.notificationSound, soundName: notificationStore.soundName)
        }
        PushLog.logger.notice("check: \(notes.count, privacy: .public) to post, permission \(String(describing: self.notificationPermission), privacy: .public)")
        var allPosted = true
        if !notes.isEmpty {
            switch notificationPermission {
            case .allowed:
                var posted = store.postedMail(account, since: cursor)
                for note in notes {
                    let receipt = note.receipt(in: notificationResult, feedAccount: account)
                    if let receipt, posted.contains(receipt) { continue }
                    let pictured = await withPicture(withheld(note))
                    guard accounts.contains(where: { $0.id == account }) else { return }
                    let accepted = await notifier.post(pictured)
                    guard accounts.contains(where: { $0.id == account }) else { return }
                    if accepted {
                        if let receipt {
                            posted.insert(receipt)
                            store.setPostedMail(posted, since: cursor, for: account)
                        }
                    } else {
                        allPosted = false
                    }
                }
            case .notAsked where canAsk && !store.asked:
                isAskingForNotifications = true
            default:
                break
            }
        }
        // Keep the old cursor after a refused post so the next check can retry it.
        // Accepted posts are remembered until the cursor is committed.
        guard accounts.contains(where: { $0.id == account }) else { return }
        if allPosted { store.setCursor(result.cursor, for: account) }
        // Recovery and badge updates are independent of posting the notifications.
        if result.expired, let key = shownInbox(of: account) {
            await refresh(key)
        } else if !result.changedThreads.isEmpty {
            // MARK: Widgets: the inbox kept here does not have it yet.
            inboxChangedSince[account] = clock.now()
            // MARK: Filters: the check ran them, after the inbox was listed.
            await relistFiltered(account)
        }
        guard !Task.isCancelled, accounts.contains(where: { $0.id == account }) else { return }
        // The badge counts all folders: what is unread outside the inbox, kept for it.
        if preferences.badgeAllFolders { await countUnreadElsewhere(account) }
    }

    /// What changed on `account`'s server since `cursor`. Offline, the network is woken
    /// toward the account's server and it is asked once more: in the background (a push,
    /// a refresh) the radio is often resting, and the engine's sockets do not wake it.
    /// A read, so asking again changes nothing. Network.
    private func checkForChanges(_ account: Account.ID, cursor: String?) async -> SyncResult? {
        await engineWakingNetwork(for: account) { try $0.checkForChanges(accountId: account, cursor: cursor) }
    }

    /// The servers `ids` reach first (a sign-in's renewal, then its mail), to wake the
    /// network toward. None for an IMAP or JMAP account: its server is the engine's to know.
    func serverHosts(of ids: [Account.ID]) -> [String] {
        let hosts = accounts.filter { ids.contains($0.id) }.compactMap { account -> String? in
            switch account.kind {
            case .gmail: "gmail.googleapis.com"
            case .microsoft: "login.microsoftonline.com"
            case .imap, .jmap: nil
            }
        }
        return Array(Set(hosts)).sorted()
    }

    // MARK: Snoozes

    /// Schedules an exact notification for each snooze's return, and takes back those
    /// cancelled, answered or of an account switched off. Disk.
    func scheduleSnoozeReturns() async {
        guard let host else { return }
        let ids = accounts.map(\.id)
        let found = try? await host.call { engine -> (Preferences, [(account: Account.ID, thread: SnoozedThread)]) in
            let all = ids.flatMap { id in ((try? engine.snoozed(accountId: id)) ?? []).map { (account: id, thread: $0) } }
            return (engine.preferences(), all)
        }
        guard let (preferences, snoozed) = found else { return }
        let pending = await notifier.pendingIDs()
        guard preferences.notifications, notificationPermission == .allowed else {
            notifier.withdraw(pending: pending, delivered: [])
            notificationStore.scheduledReturns = []
            return
        }
        let due = MailNotification.returns(snoozed, now: clock.now(), muted: quietAccounts, sound: preferences.notificationSound, soundName: notificationStore.soundName)
        let returns = await withheld(due, snoozed: snoozed)
        let wanted = Set(returns.map(\.id))
        notifier.withdraw(pending: pending.filter { !wanted.contains($0) }, delivered: [])
        for note in returns { await notifier.post(note) }
        // Those whose time came stay known as shown, until `wake_due` brings them back.
        let stillSnoozed = Set(snoozed.map { MailNotification.id(account: $0.thread.accountId ?? $0.account, thread: $0.thread.threadId) })
        notificationStore.scheduledReturns = wanted.union(notificationStore.scheduledReturns.intersection(stillSnoozed))
    }

    /// Brings back the snoozes due by now, in every account. A return whose exact
    /// notification already showed is not shown again; one that was not scheduled (iOS's
    /// limit, notifications off then) shows now. A reminder that was answered does not
    /// come back, so its notification is taken back. Network.
    func wakeDueSnoozes() async {
        guard let preferences = await engine(work: { $0.preferences() }) else { return }
        var woken: [(account: Account.ID, thread: SnoozedThread)] = []
        var answered: [String] = []
        for account in accounts.map(\.id) {
            if Task.isCancelled { break }
            let now = clock.now().milliseconds
            let outcome = await engineWakingNetwork(for: account) { engine -> ([SnoozedThread], [SnoozedThread], [SnoozedThread]) in
                let due = try engine.snoozed(accountId: account).filter { $0.untilMs <= now }
                let back = try engine.wakeDue(accountId: account)
                let left = try engine.snoozed(accountId: account)
                return (due, back, left)
            }
            guard let (due, back, left) = outcome else { continue }
            woken += back.map { (account: account, thread: $0) }
            let gone = Set(back.map(\.threadId)).union(left.map(\.threadId))
            answered += due.filter { $0.onlyIfNoReply && !gone.contains($0.threadId) }
                .map { MailNotification.id(account: $0.accountId ?? account, thread: $0.threadId) }
            if !back.isEmpty {
                if let key = shownInbox(of: account) { await refresh(key) }
                await loadSnoozed(account)
            }
        }
        if !answered.isEmpty { notifier.withdraw(pending: answered, delivered: answered) }
        guard !woken.isEmpty else { return }
        var scheduled = notificationStore.scheduledReturns
        let canNotify = preferences.notifications && notificationPermission == .allowed
        for item in woken {
            let note = MailNotification.snoozeReturn(item.thread, account: item.account, sound: preferences.notificationSound, soundName: notificationStore.soundName)
            if scheduled.remove(note.id) == nil, canNotify, !isQuiet(note.account) {
                for shown in await withheld([note], snoozed: [item]) { await notifier.post(shown) }
            }
        }
        notificationStore.scheduledReturns = scheduled
    }

    // MARK: Encrypted mail

    /// New mail as the server lists it: `check_for_changes` reads its rows from the server,
    /// where an encrypted message has only its outer subject and no words, so a thread not
    /// kept here shows as it is. One kept here that has an encrypted message, or that cannot
    /// be read, shows neither. Disk.
    private func withheld(_ note: MailNotification) async -> MailNotification {
        guard let thread = note.thread else { return note }
        let kept = await readKept(thread, account: note.account)
        let reading: MailNotification.Reading = switch kept {
        case .none: .unknown
        case .some(nil): .clear
        case .some(let kept): MailNotification.Reading(kept)
        }
        return note.withholding(reading)
    }

    /// What the store lists, a snooze's return and mail shown from the inbox kept here: its
    /// subject and words may be decrypted ones even when the messages are no longer kept, so
    /// they show only when the thread is known to have come in the clear. Disk.
    func withheld(_ notes: [MailNotification], snoozed: [(account: Account.ID, thread: SnoozedThread)]) async -> [MailNotification] {
        let senders = Dictionary(snoozed.map { item in
            (MailNotification.id(account: item.thread.accountId ?? item.account, thread: item.thread.threadId), item.thread.sender)
        }, uniquingKeysWith: { first, _ in first })
        var shown: [MailNotification] = []
        for note in notes {
            shown.append(await withheldListed(note, from: senders[note.id] ?? ""))
        }
        return shown
    }

    /// One notification made from a row of the store (`withheld(_:snoozed:)`).
    func withheldListed(_ note: MailNotification, from sender: String = "") async -> MailNotification {
        guard let thread = note.thread else { return note }
        let kept = await readKept(thread, account: note.account)
        return note.withholding(MailNotification.Reading(kept ?? nil), from: sender)
    }

    /// The thread as the device keeps it: nil inside when it does not, nil when it could not
    /// be read. A failure says nothing of the account. Disk.
    private func readKept(_ thread: String, account: Account.ID) async -> NimbraCore.MailThread?? {
        guard let host else { return nil }
        do {
            return .some(try await host.call { try $0.cachedThread(accountId: account, threadId: thread) })
        } catch {
            return nil
        }
    }

    // MARK: Read

    /// Takes the notifications of `threads` out of Notification Center (read, Done or moved
    /// here), the pushes' as well as the app's own, and sets the badge again, also when none
    /// was showing: the engine counts the inbox again once the server takes the change.
    func withdrawNotifications(of threads: Set<MailThread.ID>) async {
        let gone = await notifier.delivered().filter { note in
            guard let about = MailNotification.parse(note.id), let thread = about.thread else { return false }
            return threads.contains(MailThread.ID(account: about.account, thread: thread))
        }
        if !gone.isEmpty {
            notifier.withdraw(pending: [], delivered: gone.map(\.identifier))
        }
        await updateBadge()
    }

    /// Takes away the new mail notifications of threads read elsewhere (another device,
    /// the web), as the inbox kept on the device lists them: only those shown before the
    /// inbox was last brought up to date, so a new reply to a thread read before is never
    /// taken for read. The inbox keeps only its newest threads, so a thread it does not
    /// list is asked of the account: it goes once read, out of the inbox (archived, Done,
    /// moved) or deleted, and stays while it is unread in the inbox further down, or when
    /// the account cannot be asked. New mail filed in the user's own folders and labels
    /// (Notify about: All folders) was never in the inbox: it goes once read, in Trash or
    /// Spam, or deleted, and stays while it is unread where it was filed. Snoozes' returns
    /// stay, a thread snoozed read comes back read. Disk, and the network only for the
    /// threads not listed.
    func withdrawReadNotifications() async {
        let delivered = await notifier.delivered().filter { !$0.isReturn }
        var byAccount: [Account.ID: [(identifier: String, thread: String)]] = [:]
        var filed: Set<String> = []
        for note in delivered {
            guard let about = MailNotification.parse(note.id), let thread = about.thread,
                  let since = inboxCurrentSince[about.account], note.date < since else { continue }
            byAccount[about.account, default: []].append((note.identifier, thread))
            if note.isElsewhere { filed.insert(note.identifier) }
        }
        var gone: [String] = []
        for (account, notes) in byAccount where accounts.contains(where: { $0.id == account }) {
            guard let rows = await engine(for: account, work: { try $0.cachedThreads(accountId: account, mailbox: .inbox) }) else { continue }
            let listed = Dictionary(rows.map { ($0.id, $0.unread) }, uniquingKeysWith: { first, _ in first })
            gone += notes.filter { listed[$0.thread] == false }.map(\.identifier)
            var seen: Set<String> = []
            let unlisted = notes.map(\.thread).filter { listed[$0] == nil && seen.insert($0).inserted }
            guard !unlisted.isEmpty else { continue }
            // Failing (offline, the server) only leaves them showing: it says nothing of the
            // account, so it is never reported.
            let fresh = await engine(for: account, work: { try? $0.threadSummaries(accountId: account, threadIds: unlisted) })
            guard let fresh = fresh ?? nil, fresh.count == unlisted.count else { continue }
            let asked = Dictionary(zip(unlisted, fresh), uniquingKeysWith: { first, _ in first })
            gone += notes.filter { note in
                guard let row = asked[note.thread] else { return false }
                guard let row else { return true }
                if filed.contains(note.identifier) {
                    return !row.unread || row.labels.contains("TRASH") || row.labels.contains("SPAM")
                }
                return !(row.unread && row.labels.contains("INBOX"))
            }.map(\.identifier)
        }
        guard !gone.isEmpty else { return }
        notifier.withdraw(pending: [], delivered: gone)
    }

    /// In the background (a refresh, Gmail's push): the inboxes of the accounts with new
    /// mail notifications showing are brought up to date, and those read elsewhere go.
    /// Network, only when something shows.
    func withdrawReadNotificationsInBackground() async {
        let showing = Set(await notifier.delivered().filter { !$0.isReturn }.compactMap { MailNotification.parse($0.id)?.account })
        guard !showing.isEmpty else { return }
        for account in showing {
            if Task.isCancelled { break }
            if let key = shownInbox(of: account) { await refresh(key) }
        }
        await withdrawReadNotifications()
    }

    // MARK: Buttons

    /// The buttons new-mail notifications show, as chosen in Settings.
    var notificationButtons: [NotificationButton] { notificationStore.buttons }

    /// Shows `button` on new-mail notifications, or not: kept, and the notifications'
    /// category registered again, for the next one (and a push's) to show.
    func setNotificationButton(_ button: NotificationButton, on: Bool) {
        let buttons = NotificationButton.setting(button, on: on, in: notificationStore.buttons)
        notificationStore.buttons = buttons
        notifier.setButtons(buttons)
    }

    // MARK: Badge

    /// While the badge counts all folders (`badgeAllFolders`): the account's unread in its
    /// own folders and labels outside the inbox, kept by the engine for `badgeCount`. A
    /// failure keeps the last count. Network.
    func countUnreadElsewhere(_ account: Account.ID) async {
        _ = await engine(for: account) { try $0.countUnreadElsewhere(accountId: account) }
    }

    /// The app icon's number from the engine: unread in every inbox, 0 when it is off. The
    /// widgets follow it, also without notifications.
    func updateBadge() async {
        // MARK: Widgets
        await updateWidgets()
        guard notificationPermission == .allowed, let count = await engine(work: { try $0.badgeCount() }) else { return }
        await notifier.setBadge(Int(count))
    }

    // MARK: Answers

    /// Done, Mark as read or Delete on a notification, without opening the app (iOS gives it a few
    /// seconds in the background), or a tap that opens its thread. A snooze that is due is
    /// brought back first, so Done leaves it done rather than snoozed.
    /// `subject` is the thread's as the notification showed it; `delivered` the
    /// notification's own id, when it is not `id` (a push's), to take it away.
    func answerNotification(id: String, action: String, subject: String = "", delivered: String? = nil) async {
        if NotificationID.heldSendAccount(id) != nil { return await showHeldSend(notification: id) }
        guard let about = MailNotification.parse(id) else { return }
        do throws(MailError) { try await openEngine() } catch { return }
        if accounts.isEmpty { await reloadAccounts() }
        // One turned off since it notified: its mail is not opened here.
        guard let thread = about.thread, account(about.account)?.isOff != true else { return }
        let threadID = MailThread.ID(account: about.account, thread: thread)
        switch action {
        case SystemNotifier.done, SystemNotifier.markRead, SystemNotifier.trash:
            let change: ThreadAction = switch action {
            case SystemNotifier.done: .done
            case SystemNotifier.trash: .trash
            default: .markRead
            }
            let outcome = await engine(for: about.account) { engine in
                _ = try? engine.wakeDue(accountId: about.account)
                return try engine.apply(accountId: about.account, threadId: thread, action: change)
            }
            guard outcome != nil else { return }
            if change == .markRead { update(threadID) { $0.isUnread = false } } else { remove(threadID) }
            notifier.withdraw(pending: [], delivered: Array(Set([id, delivered ?? id])))
            await updateBadge()
            await flush()
        default:
            // MARK: Spaces: a thread of another Space's account opens in its Space.
            await showSpace(of: about.account)
            await openNotified(threadID, subject: subject)
        }
    }

    /// Opens a thread from its notification: found in what is listed, else the account's
    /// inbox brought up to date first (a snooze that just came back, new mail), else read
    /// from the server: new mail in another split of the inbox, or the app just started by
    /// the tap with nothing listed yet. `subject` names it until it is listed.
    private func openNotified(_ id: MailThread.ID, subject: String) async {
        if thread(id) == nil {
            await wakeDueSnoozes()
            if let key = shownInbox(of: id.account) { await show(key) }
        }
        if thread(id) == nil, let rows = await engine(for: id.account, work: { try $0.cachedThreads(accountId: id.account, mailbox: .inbox) }),
           let row = rows.first(where: { $0.id == id.thread }) {
            opened[id] = MailThread(row: row, account: id.account, labelNames: labelNames(id.account))
        }
        if thread(id) == nil,
           let read = await engine(for: id.account, work: { try $0.readThread(accountId: id.account, threadId: id.thread) }),
           !read.messages.isEmpty {
            opened[id] = MailThread(id: id, subject: subject, messages: read.messages.map(Message.init), isUnread: true)
        }
        guard thread(id) != nil else { return }
        notifiedThread = NotifiedThread(id: id)
    }

    /// The inbox listing of an account, as the Inbox tab lists it.
    func shownInbox(of account: Account.ID) -> ListingKey? {
        guard accounts.contains(where: { $0.id == account }) else { return nil }
        if account == accountID, inboxKey?.isEveryAccount == false { return inboxKey }
        return ListingKey(account: account, mailbox: .inbox)
    }
}
