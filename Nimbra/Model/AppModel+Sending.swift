import Foundation
import NimbraCore

/// Sending, as the Mac sends: Send keeps the message on the device (`queueSend`) and holds
/// it for the undo time from Preferences, with Undo in the toast; then it is handed to the
/// server (`deliver`). Offline, it waits for the connection and goes with the next
/// catch-up. A message that may already have gone is never sent again by itself: it goes
/// to Drafts, and the toast says to check Sent. Send later keeps the draft for a time;
/// iOS runs Nimbra only now and then in the background, so it goes when Nimbra can run.
///
/// `catchUpOutbox()` and `outboxDeadline()`, what the background tasks call, are in
/// `AppModel+ComposeHooks`.
extension AppModel {
    // MARK: Send

    /// Sends the composer's message: checked and kept by the engine, then held for the
    /// undo time. What the engine refuses (no recipient, too large) stays in the composer
    /// as a notice, and so does one that cannot be signed or encrypted as it asks, as a card
    /// (`sealable`). `without`: what the person said this one sending may go without.
    func send(_ composer: Composer, without: SendWithout? = nil) async {
        guard !composer.isSending else { return }
        composer.isSending = true
        let wasOpen = self.composer?.id == composer.id
        draftSaves.removeValue(forKey: composer.id)?.cancel()
        // Whatever becomes of this, it must not go to someone taken out.
        if composer.dropsSomeone { await takeOffList(composer) }
        // A draft save that is out finishes first: sending uses that draft up.
        while composer.isSaving { try? await clock.sleep(.milliseconds(100)) }
        composer.block = nil
        await pickUpUnsent(composer.from)
        guard let (account, message) = await sealable(composer, sendAt: nil, without: without) else {
            composer.isSending = false
            if wasOpen { bringBack(composer) }
            await saveStillScheduled(composer)
            return
        }
        let draftID = composer.draftID
        // It goes now, and not again at its time: off the list before it is handed over.
        let time = composer.scheduledFor
        guard await unschedule(composer) else {
            composer.isSending = false
            if wasOpen { bringBack(composer) }
            await saveStillScheduled(composer)
            return
        }
        let send: OutgoingSend
        do throws(MailError) {
            guard let host else { throw .notFound }
            send = try await host.call { try $0.queueSend(accountId: account, message: message, draftId: draftID) }
        } catch {
            composer.isSending = false
            refused(error, composer: composer, account: account, sendAt: nil, without: without)
            if wasOpen { bringBack(composer) }
            await putBack(composer, at: time)
            return
        }
        if self.composer?.id == composer.id { self.composer = nil }
        forgetHeld(composer)
        // Sending uses the draft up; after Undo send, its next save follows it again.
        if let draftID { forgetDraft(draftID) }
        let item = OutboxItem(send: send, composer: composer)
        outbox.append(item)
        let wait = Double(send.deliverAtMs() - clock.now().milliseconds) / 1000
        if wait > 0 {
            let now = Date.now
            show(Toast(
                icon: .send, text: String(localized: "Sending…"), action: .undoSend(item.id), duration: nil,
                countdown: now...now.addingTimeInterval(wait)
            ))
            try? await clock.sleep(.seconds(wait))
        }
        await deliver(item.id)
    }

    /// Undo send: the held message comes back to the composer, as it was. False once it
    /// has left.
    @discardableResult
    func undoSend(_ id: OutboxItem.ID) async -> Bool {
        guard let index = outbox.firstIndex(where: { $0.id == id }), outbox[index].stage == .held else { return false }
        let item = outbox[index]
        let send = item.send
        let undone = await engine(for: item.account) { _ in send.undo() } ?? false
        guard undone, let index = outbox.firstIndex(where: { $0.id == id }) else { return false }
        outbox.remove(at: index)
        if toast?.action == .undoSend(id) { dismissToast() } else { dropHeldSendToast(id) }
        item.composer.isSending = false
        present(again: item.composer)
        return true
    }

    /// Hands a held message to the server, unless it was taken back.
    private func deliver(_ id: OutboxItem.ID) async {
        guard let index = outbox.firstIndex(where: { $0.id == id }), outbox[index].stage == .held else { return }
        outbox[index].stage = .delivering
        let item = outbox[index]
        let send = item.send
        if case .undoSend(id) = toast?.action {
            // Too late for Undo: the toast stays while it goes.
            toast?.action = nil
        }
        dropHeldSendToast(id)
        let outcome = await engine(for: item.account) { _ in send.deliver() } ?? .waitingForConnection
        outbox.removeAll { $0.id == id }
        await delivered(outcome, item: item)
    }

    /// What became of a message handed to the server, said calmly.
    private func delivered(_ outcome: SendOutcome, item: OutboxItem) async {
        let send = item.send
        let account = item.account
        let subject = Self.quoted(send.subject())
        switch outcome {
        case .sent:
            reached(account)
            // An IMAP account's copy that is not in Sent yet adds a quiet note.
            let copy = send.sentCopy()
            show(Toast(
                icon: .send, text: Self.withCopyNote(String(localized: "Message sent."), copy),
                duration: Self.copyNote(copy) == nil ? .seconds(4) : Toast.telling
            ))
            if let asks = item.composer.asks { calendar.askedFor[asks.event] = asks.time }
            await doneAfterAnswer(item.composer)
        case .waitingForConnection:
            await engine(for: account) { $0.waitForConnection(send: send) }
            isOffline = true
            await loadPendingWork(account)
            show(Toast(
                icon: .wifiOff,
                text: send.isKept()
                    ? String(localized: "You’re offline. It’s sent when you’re back.")
                    : String(localized: "You’re offline. Keep Nimbra open until it’s sent: it can’t be kept on this iPhone."),
                duration: Toast.telling
            ))
        case .maybeSent(let inDrafts):
            let why = String(localized: "\(subject) may already be sent: check Sent before sending it again.")
            show(Toast(icon: .alert, text: why + " " + Self.whereNow(inDrafts: inDrafts), duration: Toast.telling))
        case .refused(let words):
            // Back on screen to fix, when nothing else is being written.
            let undone = composer == nil ? (await engine(for: account) { _ in send.undo() } ?? false) : false
            if undone {
                item.composer.isSending = false
                item.composer.notice = String(localized: "Not sent: \(words)")
                present(again: item.composer)
            } else {
                let saved = await engine(for: account) { _ in send.saveToDrafts() } ?? nil
                let why = String(localized: "\(subject) was not sent.")
                show(Toast(icon: .alert, text: why + " " + Self.whereNow(inDrafts: saved != nil), duration: Toast.telling))
            }
        case .signedOut:
            // Kept on the device: picked up again once the account is signed in.
            handle(.signedOut(accountID: account), account: account, report: false)
            show(Toast(icon: .alert, text: String(localized: "\(subject) was not sent: its account was signed out. Sign in again to send it."), duration: Toast.telling))
        case .notWaiting:
            break
        }
    }

    /// Settings › Composing: a sent reply or forward marks the conversation it answers
    /// done, as Done does, when it is still listed in an inbox.
    func doneAfterAnswer(_ composer: Composer) async {
        guard preferences.doneAfterAnswer, let answered = composer.answers, isListedInInbox(answered) else { return }
        await markDone(answered)
    }

    private func present(again composer: Composer) {
        if let open = self.composer, open.id != composer.id { close(open) }
        self.composer = composer
    }

    // MARK: Waiting for the connection

    /// While the app is in front: catches up now, then whenever the engine says something
    /// is due (a retry, a send later), until the task is cancelled.
    func keepOutboxMoving() async {
        // The deadline last looked at: one still there is a message that cannot go yet, and is
        // tried again in a minute, not over and over.
        var tried: Date?
        while !Task.isCancelled {
            await catchUpOutbox()
            let next = await outboxDeadline()
            let least: TimeInterval = next != nil && next == tried ? 60 : 5
            tried = next.flatMap { $0 <= clock.now() ? $0 : nil }
            let wait = min(max((next ?? .distantFuture).timeIntervalSince(clock.now()), least), 300)
            do { try await clock.sleep(.seconds(wait)) } catch { return }
        }
    }

    /// Messages waiting for the connection, in every account.
    var waitingCount: Int { waitingMessages.values.reduce(0, +) }

    /// The overline under the Inbox title while offline (`showsOffline`): "OFFLINE · 2
    /// WAITING". Nil when online with nothing waiting.
    var connectionSubtitle: String? {
        guard showsOffline || waitingCount > 0 else { return nil }
        guard showsOffline else { return String(localized: "\(waitingCount) WAITING") }
        return waitingCount > 0
            ? String(localized: "OFFLINE · \(waitingCount) WAITING")
            : String(localized: "OFFLINE")
    }

    /// What an earlier run left unsent, once per account and run: what never left is sent,
    /// the rest went to Drafts and the toast says so.
    func pickUpUnsent(_ account: Account.ID) async {
        guard !pickedUp.contains(account) else { return }
        guard let report = await engine(for: account, work: { try $0.unsent(accountId: account) }) else { return }
        pickedUp.insert(account)
        if phase == .signedIn, let first = report.movedToDrafts.first {
            show(Toast(icon: .alert, text: Self.leftBehind(first), duration: Toast.telling))
        }
        for send in report.toSend {
            let outcome = await engine(for: account) { _ in send.deliver() } ?? .waitingForConnection
            switch outcome {
            case .sent:
                if phase == .signedIn {
                    let said = String(localized: "Sent \(Self.quoted(send.subject())), which was waiting.")
                    let copy = send.sentCopy()
                    show(Toast(
                        icon: .send, text: Self.withCopyNote(said, copy),
                        duration: Self.copyNote(copy) == nil ? .seconds(4) : Toast.telling
                    ))
                }
            case .waitingForConnection:
                await engine(for: account) { $0.waitForConnection(send: send) }
                isOffline = true
            case .maybeSent(let inDrafts):
                if phase == .signedIn {
                    show(Toast(icon: .alert, text: String(localized: "\(Self.quoted(send.subject())) may already be sent: check Sent before sending it again.") + " " + Self.whereNow(inDrafts: inDrafts), duration: Toast.telling))
                }
            case .refused:
                let saved = await engine(for: account) { _ in send.saveToDrafts() } ?? nil
                if phase == .signedIn {
                    show(Toast(icon: .alert, text: String(localized: "\(Self.quoted(send.subject())) was not sent.") + " " + Self.whereNow(inDrafts: saved != nil), duration: Toast.telling))
                }
            case .signedOut:
                handle(.signedOut(accountID: account), account: account, report: false)
            case .notWaiting:
                break
            }
        }
    }

    func loadPendingWork(_ account: Account.ID) async {
        guard let work = await engine(for: account, work: { try $0.pendingWork(accountId: account) }) else { return }
        waitingMessages[account] = Int(work.waitingMessages)
        queuedChanges[account] = Int(work.queuedChanges)
    }

    // MARK: Send later

    /// The times Send later offers from now.
    var sendLaterTimes: [SendLaterTime] { NimbraCore.sendLaterTimes() }

    /// Send later: saves the draft and keeps it for `date`. Nimbra sends it when it next
    /// runs at or after that time. False (with a notice in the composer) when it could not.
    @discardableResult
    func scheduleSend(_ composer: Composer, at date: Date, without: SendWithout? = nil) async -> Bool {
        guard !composer.isSending else { return false }
        composer.isSending = true
        let wasOpen = self.composer?.id == composer.id
        draftSaves.removeValue(forKey: composer.id)?.cancel()
        if composer.dropsSomeone { await takeOffList(composer) }
        while composer.isSaving { try? await clock.sleep(.milliseconds(100)) }
        composer.block = nil
        guard let (account, message) = await sealable(composer, sendAt: date, without: without) else {
            composer.isSending = false
            if wasOpen { bringBack(composer) }
            await saveStillScheduled(composer)
            return false
        }
        if composer.dropsSomeone, let error = await takeOffList(composer) {
            composer.isSending = false
            composer.notice = refusal(error, account: account)
            if wasOpen { bringBack(composer) }
            return false
        }
        let draftID = composer.draftID
        let isScheduled = composer.isScheduled
        let scheduled: ScheduledSend
        do throws(MailError) {
            guard let host else { throw .notFound }
            scheduled = try await host.call { engine -> ScheduledSend in
                if isScheduled, let draftID {
                    // Another time for the same message, not one more.
                    return try engine.scheduleAgain(accountId: account, message: message, draftId: draftID, atMs: date.milliseconds)
                }
                return try engine.scheduleSend(accountId: account, message: message, draftId: draftID, atMs: date.milliseconds)
            }
        } catch {
            composer.isSending = false
            refused(error, composer: composer, account: account, sendAt: date, without: without)
            if wasOpen { bringBack(composer) }
            await saveStillScheduled(composer)
            return false
        }
        reached(account)
        if self.composer?.id == composer.id { self.composer = nil }
        forgetHeld(composer)
        composer.scheduledFor = nil
        composer.schedule = .listed
        showWritten(message, as: scheduled.draftId, was: draftID ?? scheduled.draftId, account: account)
        await loadScheduled(account)
        let when = Date(milliseconds: scheduled.atMs).formatted(date: .abbreviated, time: .shortened)
        show(Toast(icon: .clock, text: String(localized: "Scheduled for \(when).")))
        return true
    }

    // MARK: The toast

    /// Shows a toast, replacing the one up, or over it while that one can still take a message
    /// back (`heldSendToasts`); it goes after its time. With `undo`, its
    /// action is Undo, which runs it once (the closure is dropped when the toast goes).
    /// `cancel` adds Stop before it, which leaves the toast up (an action on many
    /// conversations stopping). With `open`, its action is Open instead of Undo.
    func show(
        _ toast: Toast, undo: (@MainActor () async -> Void)? = nil, cancel: (@MainActor () async -> Void)? = nil,
        open: (@MainActor () async -> Void)? = nil
    ) {
        var toast = toast
        if let up = self.toast, case .undoSend(let id) = up.action,
           outbox.contains(where: { $0.id == id && $0.stage == .held }) {
            heldSendToasts.append(up)
        }
        toastUndos = [:]
        if let undo {
            let id = UUID()
            toastUndos[id] = undo
            toast.action = .undo(id)
        }
        if let open {
            let id = UUID()
            toastUndos[id] = open
            toast.action = .open(id)
        }
        if let cancel {
            let id = UUID()
            toastUndos[id] = cancel
            toast.cancel = .cancel(id)
        }
        self.toast = toast
        guard let duration = toast.duration else { return }
        Task { [clock] in
            try? await clock.sleep(duration)
            if self.toast?.id == toast.id { self.dismissToast() }
        }
    }

    /// Takes the toast down; a held message's under it takes its place.
    func dismissToast() {
        toast = heldSendToasts.popLast()
        toastUndos = [:]
    }

    /// The message was taken back or is leaving: its toast is no longer under another.
    private func dropHeldSendToast(_ id: OutboxItem.ID) {
        heldSendToasts.removeAll { $0.action == .undoSend(id) }
    }

    /// The toast's action was tapped.
    func run(_ action: Toast.Action) async {
        switch action {
        case .undoSend(let id):
            await undoSend(id)
        case .undo(let id), .open(let id):
            guard let undo = toastUndos.removeValue(forKey: id) else { return }
            dismissToast()
            await undo()
        case .cancel(let id):
            guard let cancel = toastUndos.removeValue(forKey: id) else { return }
            toast?.cancel = nil
            await cancel()
        }
    }

    // MARK: Words

    /// A subject in quotes, shortened as the Mac shortens it; "A message" without one.
    static func quoted(_ subject: String) -> String {
        let subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subject.isEmpty else { return String(localized: "A message") }
        let short = subject.count > 40 ? subject.prefix(39) + "…" : Substring(subject)
        return "“\(short)”"
    }

    static func whereNow(inDrafts: Bool) -> String {
        inDrafts ? String(localized: "It is in Drafts.") : String(localized: "It is kept on this iPhone.")
    }

    static func leftBehind(_ moved: MovedToDrafts) -> String {
        let subject = quoted(moved.subject)
        let why = switch moved.why {
        case .maybeSent: String(localized: "\(subject) may already be sent: check Sent before sending it again.")
        case .refused: String(localized: "\(subject) was not sent.")
        case .writing: String(localized: "\(subject) was still being written when Nimbra quit.")
        case .unscheduled: String(localized: "\(subject) was to be sent later, and Nimbra quit before keeping it.")
        }
        return why + " " + whereNow(inDrafts: moved.inDrafts)
    }

    static func backOnline(_ done: CatchUpResult) -> String {
        if let first = done.movedToDrafts.first {
            let subject = quoted(first.subject)
            let what = first.why == .maybeSent
                ? String(localized: "Back online. \(subject) may already be sent: check Sent.")
                : String(localized: "Back online. \(subject) could not be sent.")
            return what + " " + whereNow(inDrafts: first.inDrafts)
        }
        if done.sent == 1 { return withCopyNote(String(localized: "Back online. The waiting message was sent."), done.sentCopy) }
        if done.sent > 1 { return withCopyNote(String(localized: "Back online. \(done.sent) waiting messages were sent."), done.sentCopy) }
        return String(localized: "Back online.")
    }
}
