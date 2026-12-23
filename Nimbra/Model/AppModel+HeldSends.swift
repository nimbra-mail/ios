import Foundation
import NimbraCore

/// A Send later message that was due and stays unsent, because it cannot be signed or
/// encrypted as it asks.
nonisolated struct HeldSend: Identifiable, Equatable, Sendable {
    let account: Account.ID
    let draft: String
    /// When it was to go: scheduled again, it is told again.
    let atMs: Int64
    let subject: String
    /// What is missing; nil when its draft cannot be read here (why is not known), and so
    /// not opened.
    let problem: ProtectionProblem?

    /// What it is remembered by once told: ids and a time, nothing of the message.
    var id: String { Self.id(account: account, draft: draft, atMs: atMs) }

    static func id(account: Account.ID, draft: String, atMs: Int64) -> String {
        "\(NotificationID.heldSend(account: account, draft: draft)):\(atMs)"
    }

    /// The notification's id in a remembered one: without its time.
    static func notification(of id: String) -> String {
        id.lastIndex(of: ":").map { String(id[..<$0]) } ?? id
    }

    /// Why it was not sent, in words.
    var why: String {
        problem.map { MailError.protection($0).message } ?? String(localized: "Nimbra can’t read its draft on this iPhone.")
    }
}

/// Held while due messages are sent (`catchUpOutbox`) and while one is taken off Send later to
/// be opened (`openHeldSend`), so a message is either sent or opened, never both. One for the
/// whole process, not for an `AppModel`: they all share the engine. First come, first served.
final class SendLaterLock {
    static let shared = SendLaterLock()

    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func whileHeld<T>(_ work: @MainActor () async -> T) async -> T {
        if isHeld {
            // Handed over by the one before, still held.
            await withCheckedContinuation { waiting.append($0) }
        } else {
            isHeld = true
        }
        let answer = await work()
        if waiting.isEmpty { isHeld = false } else { waiting.removeFirst().resume() }
        return answer
    }
}

/// Send later that was due and could not be protected as asked: the engine keeps it on its
/// list and tries again, never with less, and says nothing. So Nimbra looks, says which
/// message and why, once, and opens it. In the background a notification says only that there
/// is one: the subject may be what was to be encrypted.
extension AppModel {
    /// Looks at what an account's Send later list still has past its time, after the engine
    /// sent what it could (`catchUpOutbox`): one that cannot be protected is told of, here or
    /// with `inBackground` by a notification. One already told of is left alone until it is
    /// off the list. Network, only for one not looked at yet.
    func checkHeldSends(_ account: Account.ID, inBackground: Bool) async {
        let now = clock.now().milliseconds
        let due = (scheduledSends[account] ?? []).filter { $0.atMs <= now }
        let ids = Set(due.map { HeldSend.id(account: account, draft: $0.draftId, atMs: $0.atMs) })
        // Sent, taken off, or put off: forgotten, and so told again if it comes to that again.
        forgetHeldSends(account, but: ids)
        for send in due {
            let id = HeldSend.id(account: account, draft: send.draftId, atMs: send.atMs)
            guard !heldSends.contains(where: { $0.id == id }), !notificationStore.toldHeldSends.contains(id),
                  let held = await held(send, account: account),
                  // Opened, sent or taken off while it was looked at.
                  scheduledSends[account]?.contains(send) == true, !heldSends.contains(where: { $0.id == id }) else { continue }
            heldSends.append(held)
        }
        if inBackground { await notifyHeldSends(account) }
    }

    /// One notification for each message held that none was shown for yet.
    private func notifyHeldSends(_ account: Account.ID) async {
        let held = heldSends.filter { $0.account == account && !notificationStore.notifiedHeldSends.contains($0.id) }
        guard !held.isEmpty, notificationPermission == .allowed,
              let preferences = await engine(work: { $0.preferences() }), preferences.notifications else { return }
        for send in held {
            notificationStore.notifiedHeldSends.insert(send.id)
            await notifier.post(.heldSend(
                account: account, draft: send.draft, sound: preferences.notificationSound, soundName: notificationStore.soundName
            ))
        }
    }

    /// Whether a due message is held for its protection: its draft as it was saved, asked of
    /// the engine as Send asks. Nil when it is not, or when that cannot be told now (offline,
    /// the server).
    private func held(_ send: ScheduledSend, account: Account.ID) async -> HeldSend? {
        guard let host else { return nil }
        let id = send.draftId
        do throws(MailError) {
            let draft = try await host.call { try $0.draft(accountId: account, draftId: id) }
            let message = asSaved(draft, account: account)
            guard message.protection != nil else { return nil }
            let problem = try await host.call { try $0.protectionProblem(accountId: account, message: message) }
            guard let problem else { return nil }
            let subject = draft.subject.isEmpty ? send.subject : draft.subject
            return HeldSend(account: account, draft: id, atMs: send.atMs, subject: subject, problem: problem)
        } catch {
            guard case .failed(let words) = error, words.contains(Self.unreadableDraft) else { return nil }
            return HeldSend(account: account, draft: id, atMs: send.atMs, subject: send.subject, problem: nil)
        }
    }

    /// The engine's words for a draft it could not read, whatever the cause: a missing key is
    /// only one (it has no kind of its own).
    private nonisolated static let unreadableDraft = "That draft could not be read."

    /// A draft as the engine sends it: from the alias it was saved with, as `openDraft` has it.
    /// A From that is neither the account's own address nor an alias known here goes as it is.
    func asSaved(_ draft: DraftMessage, account: Account.ID) -> OutgoingMessage {
        let composer = Composer(draft: draft, from: account)
        composer.alias = self.account(account)?.alias(draft.from?.address)
        var message = composer.outgoing
        if !hasKnownFrom(draft, account: account) { message.from = draft.from }
        return message
    }

    /// Whether a draft is from the account's own address (it names none, or that one) or one
    /// of its aliases.
    private func hasKnownFrom(_ draft: DraftMessage, account: Account.ID) -> Bool {
        guard let from = draft.from?.address else { return true }
        guard let own = self.account(account) else { return false }
        return own.email.caseInsensitiveCompare(from) == .orderedSame || own.alias(from) != nil
    }

    // MARK: What the person says

    /// The held message to tell of now: never over a message being written (Open would put it
    /// away), a sheet or another alert.
    var heldSendShown: HeldSend? {
        guard phase == .signedIn, composer == nil, alert == nil, addingAccount == nil, !showsSettings,
              !isAskingForNotifications else { return nil }
        return heldSends.first
    }

    /// Not now: the message stays in Drafts, and still goes by itself once it can be protected.
    func leaveHeldSend(_ held: HeldSend) {
        notificationStore.toldHeldSends.insert(held.id)
        let notification = NotificationID.heldSend(account: held.account, draft: held.draft)
        notifier.withdraw(pending: [notification], delivered: [notification])
        heldSends.removeAll { $0.id == held.id }
    }

    /// Open: the message in Compose with what is missing said there, off Send later first, so
    /// it cannot go behind the one writing it. One sent or taken off meanwhile is not opened.
    /// Network.
    func openHeldSend(_ held: HeldSend) async {
        // Off the screen while it is fetched; back when it cannot be.
        heldSends.removeAll { $0.id == held.id }
        let account = held.account
        let id = held.draft
        // The engine's list, not the one shown: taking off what is no longer there succeeds
        // too. Nil inside: it had already left the list.
        let taken: DraftMessage?? = await SendLaterLock.shared.whileHeld {
            await self.engine(for: account, report: true) { engine -> DraftMessage? in
                guard try engine.scheduledSends(accountId: account).contains(where: { $0.draftId == id }) else { return nil }
                let draft = try engine.draft(accountId: account, draftId: id)
                try engine.cancelScheduled(accountId: account, draftId: id)
                return draft
            }
        }
        guard let taken else {
            if !heldSends.contains(where: { $0.id == held.id }) { heldSends.append(held) }
            return
        }
        leaveHeldSend(held)
        await loadScheduled(account)
        guard let draft = taken else { return }
        let composer = await openDraft(draft, listedAs: MailThread.ID(account: account, thread: draft.threadId))
        // A From not known here opens as the account's own address, which Send checks for itself.
        guard let problem = held.problem, composer.protection != nil, hasKnownFrom(draft, account: account) else { return }
        composer.block = ProtectionBlock(problem: problem, about: composer.about, sendAt: nil, without: nil)
    }

    /// Its notification was tapped: what is held is said in the app, again if it was put off.
    func showHeldSend(notification: String) async {
        guard let account = NotificationID.heldSendAccount(notification) else { return }
        do throws(MailError) { try await openEngine() } catch { return }
        if accounts.isEmpty { await reloadAccounts() }
        guard accounts.contains(where: { $0.id == account }) else { return }
        notificationStore.toldHeldSends = notificationStore.toldHeldSends.filter { HeldSend.notification(of: $0) != notification }
        await loadScheduled(account)
        await checkHeldSends(account, inBackground: false)
    }

    /// Nothing stays of what an account held, `but` those: they left its list, or the account
    /// was removed or turned off.
    func forgetHeldSends(_ account: Account.ID, but ids: Set<String> = []) {
        let its = NotificationID.heldSend(account: account, draft: "")
        let gone = { (id: String) in id.hasPrefix(its) && !ids.contains(id) }
        let notified = notificationStore.notifiedHeldSends.filter(gone)
        if !notified.isEmpty {
            // Put off to another time, it is the same notification.
            let kept = Set(notificationStore.notifiedHeldSends.subtracting(notified).map(HeldSend.notification(of:)))
            let shown = Set(notified.map(HeldSend.notification(of:))).subtracting(kept).sorted()
            notifier.withdraw(pending: shown, delivered: shown)
            notificationStore.notifiedHeldSends.subtract(notified)
        }
        let told = notificationStore.toldHeldSends
        if told.contains(where: gone) { notificationStore.toldHeldSends = told.filter { !gone($0) } }
        if heldSends.contains(where: { gone($0.id) }) { heldSends.removeAll { gone($0.id) } }
    }
}
