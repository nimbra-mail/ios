import Foundation
import NimbraCore

/// What other areas call to write and send: the Thread screen (`startAnswer`,
/// `startUnsubscribe`), Drafts (`openDraft`), the tab bar (`compose`), links
/// (`openMailto`), and the background tasks (`catchUpOutbox`, `outboxDeadline`). The rest
/// is in `AppModel+Compose` and `AppModel+Sending`.
extension AppModel {
    // MARK: Opening the composer

    /// A new, empty message from the account shown, from Gmail's default address (as in
    /// Gmail), with that address's signature; `template`: filled with it.
    func compose(from template: MailTemplate? = nil) async {
        guard let from = defaultFrom else { return }
        let composer = Composer(kind: .new, from: from)
        composer.alias = account(from)?.newMessageAlias
        composer.applyAlwaysBcc(account(from)?.alwaysBcc ?? [])
        composer.signature = await startingSignature(for: from, alias: composer.alias)
        await startProtected(composer)
        if let template { composer.start(from: template) }
        present(composer)
    }

    /// Answers a thread's latest message, or the one message a row is of (`isMessage`): who it
    /// goes to, the subject, the quote, a forward's files and the account's default signature
    /// come from the engine. The composer opens once they are there; a failure shows in an alert.
    func startAnswer(_ answer: Answer, to thread: MailThread.ID) async {
        let date = self.thread(thread)?.latest?.date ?? self.thread(thread)?.date ?? clock.now()
        let dateText = date.formatted(date: .abbreviated, time: .shortened)
        // With whether what it answers came encrypted: not known, the answer does not open, as
        // it would quote it in the clear.
        let begun = await engine(for: thread.account, report: true) { engine -> (DraftStart, MessageProtection?) in
            let started = try engine.startAnswer(accountId: thread.account, threadId: thread.thread, kind: answer.kind, dateText: dateText)
            // From one message's row, that message alone is answered, whatever came after it.
            let read = try engine.thread(of: thread)
            guard !read.messages.isEmpty else { throw NimbraError.NotFound }
            return (started, .answering(read.messages))
        }
        guard let (started, protection) = begun else { return }
        let composer = Composer(kind: answer.composerKind, from: thread.account)
        composer.answers = thread
        composer.to = started.to
        // Reply-all keeps who was on Cc, and on the account's own message who was on Bcc.
        composer.cc = started.cc
        composer.bcc = started.bcc
        composer.showsCcBcc = !started.cc.isEmpty || !started.bcc.isEmpty
        composer.applyAlwaysBcc(account(thread.account)?.alwaysBcc ?? [])
        composer.subject = started.subject
        composer.quoted = started.quoted
        composer.kept = started.kept
        composer.reply = started.reply
        composer.signature = started.signature.map { Composer.Signature($0) }
        // From the alias the answered message was sent to, as on the Mac.
        composer.alias = account(thread.account)?.alias(started.from)
        composer.protection = protection
        await startProtected(composer)
        present(composer)
    }

    /// Opens the draft in a Drafts thread to go on writing it, from the server (never a
    /// kept copy, so it is what was last saved). One saved here is asked for by its draft
    /// id, as its thread may have just changed (`followDraft`). A draft that is gone (sent,
    /// discarded or trashed elsewhere) takes its row out of Drafts, which is listed again,
    /// rather than leaving a row that opens nothing.
    func openDraft(thread: MailThread.ID) async {
        guard let host else { return }
        let read: (draft: DraftMessage, send: ScheduledSend?)
        let byID = savedDrafts[thread]
        do throws(MailError) {
            read = try await host.call { engine -> (draft: DraftMessage, send: ScheduledSend?) in
                let draft = if let byID {
                    try engine.draft(accountId: thread.account, draftId: byID)
                } else {
                    try engine.draftForThread(accountId: thread.account, threadId: thread.thread)
                }
                let send = try engine.scheduledSends(accountId: thread.account).first { $0.draftId == draft.id }
                return (draft: draft, send: send)
            }
        } catch {
            guard Self.isDraftGone(error) else {
                handle(error, account: thread.account, report: true)
                return
            }
            reached(thread.account)
            if let byID { savedDrafts = savedDrafts.filter { $0.value != byID } }
            for key in listings.keys where key.account == thread.account && key.mailbox == .drafts {
                listings[key]?.threads.removeAll { $0.id == thread }
            }
            show(Toast(icon: .alert, text: String(localized: "That draft is no longer in Gmail.")))
            await refreshDrafts(thread.account)
            return
        }
        reached(thread.account)
        if let send = read.send {
            // It goes by itself: opened so that it keeps its time and is never sent twice.
            await openScheduled(ScheduledItem(account: thread.account, send: send), listedAs: thread)
        } else {
            await openDraft(read.draft, listedAs: thread)
        }
    }

    /// Opens a draft just read to go on writing it; `thread`: its row in Drafts, `scheduledFor`:
    /// when it goes by itself (`openScheduled`).
    @discardableResult
    func openDraft(_ draft: DraftMessage, listedAs thread: MailThread.ID, scheduledFor: Date? = nil) async -> Composer {
        let composer = Composer(draft: draft, from: thread.account)
        composer.scheduledFor = scheduledFor
        composer.alias = account(thread.account)?.alias(draft.from?.address)
        composer.recallAlwaysBcc(account(thread.account)?.alwaysBcc ?? [])
        composer.scheduledTo = composer.addressees
        composer.seenChips = [composer.to, composer.cc, composer.bcc]
        composer.isKeptDraft = true
        composer.listedAs = thread
        if let signature = composer.signature {
            // Its id, when it is one of the account's signatures as they are now.
            let known = await signatures(for: thread.account)
            composer.signature?.id = await savedSignature(like: signature.html, in: known)
        }
        await loadSecurity(composer)
        present(composer)
        return composer
    }

    /// The saved signature a draft's is: the draft may hold its pictures themselves, where
    /// the saved one has their addresses.
    private func savedSignature(like html: String, in known: [SignatureInfo]) async -> String? {
        for signature in known {
            if signature.html == html { return signature.id }
            guard signature.html.contains(SignaturePictures.scheme) else { continue }
            if await signatureShown(signature.html) == html { return signature.id }
        }
        return nil
    }

    /// The engine found no draft for the thread: core's `DraftGone`, which reaches Swift
    /// as `NotFound` or as its own words.
    nonisolated static func isDraftGone(_ error: MailError) -> Bool {
        switch error {
        case .notFound: true
        case .failed(let message): message.contains("That draft is no longer in Gmail.")
        default: false
        }
    }

    /// Who a link asks to write as (`from=`): an account that is on, by its own address, or
    /// one of their aliases (the one new mail is from first). Nil for anyone else's address:
    /// whoever made the link does not decide who mail is from.
    private func ownSender(_ from: String) -> (account: Account.ID, alias: Account.Alias?)? {
        let address = Recipients.address(of: from)
        guard !address.isEmpty else { return nil }
        if let own = accounts.first(where: { $0.email.caseInsensitiveCompare(address) == .orderedSame }) { return (own.id, nil) }
        let usual = defaultFrom
        for account in accounts.filter({ $0.id == usual }) + accounts.filter({ $0.id != usual }) {
            if let alias = account.alias(address) { return (account.id, alias) }
        }
        return nil
    }

    /// A `mailto:` link as a new message, from the address it asks for when that is one of
    /// the user's own (`ownSender`). False when it is not one, or there is no account
    /// to write from yet.
    @discardableResult
    func openMailto(_ url: URL) -> Bool {
        guard phase == .signedIn, let usual = defaultFrom,
              let mailto = parseMailto(link: url.absoluteString) else { return false }
        let asked = mailto.from.flatMap(ownSender)
        let from = asked?.account ?? usual
        let composer = Composer(mailto: mailto, from: from)
        let alias = asked == nil ? account(from)?.newMessageAlias : asked?.alias
        composer.alias = alias
        composer.applyAlwaysBcc(account(from)?.alwaysBcc ?? [])
        present(composer)
        Task {
            let signature = await startingSignature(for: from, alias: alias)
            if composer.signature == nil, composer.from == from, composer.alias == alias { composer.signature = signature }
            await startProtected(composer)
        }
        return true
    }

    /// Leaving a mailing list by mail, as the Mac does: a prepared message to the list's
    /// address, from the account the mail came to, with exactly the subject and text the
    /// list asked for and no signature (a program reads it). It opens in the composer for
    /// the person to send; never into a message being written, which would gain the list
    /// as a recipient.
    func startUnsubscribe(to: String, subject: String, body: String, account: Account.ID) async {
        if composer != nil {
            show(Toast(icon: .alert, text: String(localized: "Finish or close what you are writing, then tap Unsubscribe again."), duration: Toast.telling))
            return
        }
        let composer = Composer(kind: .new, from: account)
        composer.to = Recipients.chips(to)
        composer.subject = subject
        composer.text = body
        composer.written = body.isEmpty ? "<div><br></div>" : textToHtml(text: body)
        composer.signature = nil
        composer.applyAlwaysBcc(self.account(account)?.alwaysBcc ?? [])
        // A program reads it: no key with it, whatever the account's new messages carry.
        composer.wantsKey = false
        await startProtected(composer)
        present(composer)
    }

    // MARK: The outbox, for the background tasks

    /// Catches every account up: what an earlier run left (`unsent`), Send later that is
    /// due (`sendDueWithReport`), then what waited for the connection (`catchUp`). Safe to
    /// call often: from the foreground, from a background task (`inBackground`), when back
    /// online. Messages closed unsaved are saved too (`saveHeldDrafts`).
    func catchUpOutbox(inBackground: Bool = false) async {
        guard host != nil, !accounts.isEmpty else { return }
        // Also in the background: a scheduled message kept with changes is not to go without them.
        await restoreHeldDrafts()
        if !inBackground { offerKept() }
        for account in accounts.map(\.id) {
            if Task.isCancelled { break }
            await saveHeldDrafts(of: account, inBackground: inBackground)
            await pickUpUnsent(account)
            // Never while one of them is being taken off to be opened (`openHeldSend`), or is
            // being written (`sendDue`).
            // While the iPhone is locked, what is kept cannot be read: nothing goes then, as it may
            // be one of those.
            let mayBeChanged = inBackground && !areHeldDraftsRestored
            let reports = mayBeChanged ? [] : await SendLaterLock.shared.whileHeld { await self.sendDue(account) }
            tellScheduled(reports)
            await loadPendingWork(account)
            await loadScheduled(account)
            await checkHeldSends(account, inBackground: inBackground)
            guard waitingMessages[account, default: 0] > 0 || queuedChanges[account, default: 0] > 0 else { continue }
            guard let done = await engineWakingNetwork(for: account, work: { try $0.catchUp(accountId: account) }) else { continue }
            reached(account)
            await loadPendingWork(account)
            if phase == .signedIn, done.done || done.sent > 0 || !done.movedToDrafts.isEmpty {
                show(Toast(icon: .send, text: Self.backOnline(done), duration: Toast.telling))
            }
        }
    }

    /// The soonest time anything waits for: a send later, or the next retry while a
    /// message waits for the connection. For a background task's earliest begin date.
    func outboxDeadline() async -> Date? {
        var soonest: Int64?
        for account in accounts.map(\.id) {
            let work = await engine(for: account) { try $0.pendingWork(accountId: account) }
            if let next = work?.nextDeadlineMs { soonest = min(soonest ?? next, next) }
        }
        return soonest.map(Date.init(milliseconds:))
    }

}
