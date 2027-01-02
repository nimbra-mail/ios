import Foundation
import NimbraCore

/// Gatekeeper, as on the Mac (the engine's `screener.rs`): mail from someone the person does
/// not know waits for an answer instead of showing in the inbox, counting or notifying. The
/// engine leaves it out of the inbox by itself; here is who waits, and answering them. Off for
/// every account until it is turned on, and each device has its own, with its own answers.
extension AppModel {
    // MARK: Who waits

    /// The mail that waits in the inbox `key` lists: its account's, or every account's.
    func waitingMail(in key: ListingKey?) -> [MailThread] {
        guard let key, key.mailbox == .inbox else { return [] }
        return key.isEveryAccount ? waitingMail : waitingMail.filter { $0.id.account == key.account }
    }

    /// Who waits there, each once by their newest mail: the line over the inbox counts people.
    func waitingSenders(in key: ListingKey?) -> [MailThread] {
        var seen: Set<WaitingSender> = []
        return waitingMail(in: key).filter { thread in WaitingSender(thread).map { seen.insert($0).inserted } ?? true }
    }

    func isWaiting(_ id: MailThread.ID) -> Bool {
        waitingMail.contains { $0.id == id }
    }

    /// Who waits, as the device last looked it up, in the accounts of the Space shown. Read
    /// whenever the inbox is. A read overtaken by a later one, an answer or another Space
    /// changes nothing. Disk.
    func loadWaitingMail() async {
        guard phase == .signedIn else { return }
        waitingRevision += 1
        let (revision, space) = (waitingRevision, spaceGeneration)
        guard let rows = await engine(work: { try $0.screenerWaiting(accountId: nil) }),
              revision == waitingRevision, space == spaceGeneration else { return }
        let threads = rows.map { row in
            MailThread(row: row, account: row.accountId ?? "", labelNames: labelNames(row.accountId ?? ""))
        }
        // Someone just answered still waits for the engine until it is done.
        waitingMail = threads.filter { thread in WaitingSender(thread).map { !answeringSenders.contains($0) } ?? true }
    }

    /// The Gatekeeper list opened: the inboxes looked through again for who waits. Network.
    func checkWaitingMail() async {
        await loadWaitingMail()
        let before = Set(waitingMail.map(\.id))
        _ = await engine { try $0.checkScreener(accountId: nil) }
        await loadWaitingMail()
        // Someone found to be known is in the inbox at once.
        if !before.isSubset(of: waitingMail.map(\.id)) { await relistInboxes(nil) }
    }

    /// An inbox came up to date: listed again when an answer was given while it was coming
    /// (`answers`: `gatekeeperGeneration` as it started), as what it brought is from before. Disk.
    func inboxRefreshed(_ key: ListingKey, answers: Int) async {
        guard key.mailbox.isInboxLike else { return }
        var seen = answers
        while seen != gatekeeperGeneration {
            seen = gatekeeperGeneration
            await relistInboxes(key.isEveryAccount ? nil : key.account)
            if !key.isEveryAccount { await loadCachedCounts(key.account) }
        }
    }

    /// Lists the inboxes shown again, an account's (nil: every one's) and those of every account
    /// merged: someone was let in, or waits again. From the device, so also offline; a list of
    /// messages, which is not kept, from the server.
    private func relistInboxes(_ account: Account.ID?) async {
        let keys = listings.keys.filter { $0.mailbox.isInboxLike && (account == nil || $0.isEveryAccount || $0.account == account) }
        for key in keys {
            if listsMessages(key.mailbox) {
                if key.isEveryAccount {
                    await refreshEveryMessages(key.mailbox, again: true)
                } else {
                    await refreshMessages(key, again: true)
                }
                continue
            }
            let (rowsNow, space) = (rowsGeneration, spaceGeneration)
            let rows = await engine(for: key.isEveryAccount ? nil : key.account) { engine -> [NimbraCore.ThreadRow] in
                guard key.isEveryAccount else { return try engine.cachedThreads(accountId: key.account, mailbox: key.mailbox) }
                return try key.mailbox == .inbox ? engine.cachedAllInboxes() : engine.cachedEveryMailbox(mailbox: key.mailbox)
            }
            guard rowsNow == rowsGeneration, space == spaceGeneration else { return }
            guard let rows, listings[key] != nil else { continue }
            let names = labelNamesByAccount
            let threads = rows.map { row in
                let account = key.isEveryAccount ? row.accountId ?? "" : key.account
                return MailThread(row: row, account: account, labelNames: names[account] ?? [:])
            }
            listings[key]?.threads = keepingOutLeft(threads, in: key, fresh: false)
            askAttachmentFlags(key)
        }
    }

    /// A thread taken off the list by a change that was refused waits again: at once, then as
    /// the engine has it. Nothing for one that did not wait. Disk.
    func waitsAgain(_ thread: MailThread?) async {
        guard let thread else { return }
        putBackWaiting([thread])
        await loadWaitingMail()
    }

    // MARK: Answering

    /// What an answer took off the list.
    struct SenderAnswer {
        let sender: WaitingSender
        let name: String
        let accepted: Bool
        let threads: [MailThread]
    }

    /// Accept (their mail reaches the inbox, now and later) or Block (it goes to Blocked) for
    /// the sender of a thread that waits. All their mail in that account leaves the list at
    /// once, and a toast says so with Undo. Refused, they wait again and it says why. Accept is
    /// the disk's and works offline; Block needs the network.
    func answerSender(of id: MailThread.ID, accept: Bool) async {
        guard let thread = waitingMail.first(where: { $0.id == id }), let person = thread.sender,
              let sender = WaitingSender(thread), let host, answeringSenders.insert(sender).inserted else { return }
        let answered = SenderAnswer(
            sender: sender, name: person.nameOrAddress, accepted: accept, threads: waitingMail.filter { WaitingSender($0) == sender }
        )
        waitingRevision += 1
        waitingMail.removeAll { WaitingSender($0) == sender }
        do throws(MailError) {
            try await host.call { engine in
                if accept {
                    try engine.letSenderIn(accountId: sender.account, address: person.email)
                } else {
                    try engine.blockWaitingSender(accountId: sender.account, address: person.email)
                }
            }
        } catch {
            settled(sender)
            putBackWaiting(answered.threads)
            handle(error, account: sender.account, report: false)
            show(Toast(icon: .alert, text: refusal(error, accept: accept), duration: Toast.telling))
            await loadWaitingMail()
            return
        }
        settled(sender)
        await loadStarredSenders()
        say(answered)
        if accept {
            await listLetIn(answered.threads)
        } else {
            reached(sender.account)
        }
        await afterAnswer(answered)
        if accept { filterAgain(sender.account) }
    }

    /// The toast for an answer, with Undo. While the one for the answers before it is up, one
    /// toast speaks for all of them, and its Undo takes them all back.
    private func say(_ answer: SenderAnswer) {
        let before = answerNotice.flatMap { $0.toast == toast?.id ? $0.answers : nil } ?? []
        let answers = before + [answer]
        let text = if answers.count > 1 {
            String(localized: "\(answers.count) senders answered")
        } else if answer.accepted {
            String(localized: "\(answer.name) can reach your inbox")
        } else {
            String(localized: "Blocked \(answer.name)")
        }
        // Six seconds, as the Mac's Undo pill.
        let notice = Toast(icon: answers.contains(where: \.accepted) ? .check : .ban, text: text, duration: .seconds(6))
        show(notice) { [weak self] in await self?.undoAnswers(answers) }
        answerNotice = (notice.id, answers)
    }

    /// Undo on the toast: those senders wait again, and their mail is off the inbox, or out of
    /// Blocked. Network after Block, else disk.
    func undoAnswers(_ answers: [SenderAnswer]) async {
        guard let host else { return }
        var (undone, offline, refused): ([SenderAnswer], [SenderAnswer], Bool) = ([], [], false)
        for answer in answers {
            let sender = answer.sender
            do throws(MailError) {
                try await host.call { try $0.undoSenderAnswer(accountId: sender.account, address: sender.address) }
            } catch {
                handle(error, account: sender.account, report: false)
                if error == .offline, !answer.accepted { offline.append(answer) } else { refused = true }
                continue
            }
            settled(sender)
            let ids = Set(answer.threads.map(\.id))
            for key in listings.keys where key.mailbox.isInboxLike { listings[key]?.threads.removeAll { ids.contains($0.id) } }
            putBackWaiting(answer.threads)
            undone.append(answer)
        }
        if !offline.isEmpty {
            // They are still blocked: Undo is offered again, for when the connection is back.
            show(Toast(icon: .alert, text: String(localized: "You’re offline. Undoing a block needs a connection."), duration: Toast.telling)) { [weak self] in
                await self?.undoAnswers(offline)
            }
        } else if refused {
            show(Toast(icon: .alert, text: String(localized: "This setting could not be changed."), duration: Toast.telling))
        }
        guard !undone.isEmpty else { return }
        await loadStarredSenders()
        await loadWaitingMail()
        for answer in undone { await afterAnswer(answer) }
    }

    /// The engine is done with an answer, or its Undo: what was read before it is out of date.
    private func settled(_ sender: WaitingSender) {
        answeringSenders.remove(sender)
        gatekeeperChanged()
    }

    private func gatekeeperChanged() {
        gatekeeperGeneration += 1
        waitingRevision += 1
    }

    /// Why an answer was not kept.
    private func refusal(_ error: MailError, accept: Bool) -> String {
        if accept { return String(localized: "This setting could not be changed.") }
        if error == .offline { return String(localized: "You’re offline. Blocking a sender needs a connection.") }
        return error.message
    }

    /// The threads an answer or a refused change took wait again, until the device's own list
    /// is read.
    private func putBackWaiting(_ threads: [MailThread]) {
        let listed = Set(waitingMail.map(\.id))
        let back = threads.filter { !listed.contains($0.id) }
        waitingMail = (waitingMail + back).sorted { $0.date > $1.date }
    }

    /// Threads let in, in the inboxes listed at once, as the device keeps them now: also
    /// offline. (Messages listed one by one are not kept; the refresh after lists them.) Disk.
    private func listLetIn(_ threads: [MailThread]) async {
        guard let account = threads.first?.id.account, !listsMessages(.inbox) else { return }
        for thread in threads { forgetLeft(thread.id) }
        let (ids, names) = (Set(threads.map(\.id.thread)), labelNames(account))
        let (rowsNow, space) = (rowsGeneration, spaceGeneration)
        guard let rows = await engine(for: account, work: { try $0.cachedThreads(accountId: account, mailbox: .inbox) }),
              rowsNow == rowsGeneration, space == spaceGeneration else { return }
        let letIn = rows.filter { ids.contains($0.id) }.map { MailThread(row: $0, account: account, labelNames: names) }
        for key in [ListingKey(account: account, mailbox: .inbox), .allInboxes] {
            guard var listed = listings[key]?.threads else { continue }
            listed += letIn.filter { thread in !listed.contains { $0.id == thread.id } }
            listings[key]?.threads = listed.sorted { $0.date > $1.date }
        }
    }

    /// The account's inbox again, its counts and the badge, and who is blocked. Network.
    private func afterAnswer(_ answer: SenderAnswer) async {
        let account = answer.sender.account
        await loadCachedCounts(account)
        await updateBadge()
        if !answer.accepted {
            await loadBlocked(account)
            // MARK: Push: the extension skips the sender too.
            await writePushSnapshot()
        }
        // The account's own first: newer than a merged refresh under way, which it survives.
        let inbox = ListingKey(account: account, mailbox: .inbox)
        await refresh(inbox)
        if let key = inboxKey, key != inbox, key.mailbox != .inbox || listsMessages(.inbox) { await refreshInbox() }
    }

    // MARK: Settings

    /// Which accounts hold mail back. One that cannot be read stays as it was shown, and is not
    /// pushed meanwhile (`pushTellsTooMuch`). Disk.
    func loadGatekeeper() async {
        let ids = accounts.map(\.id)
        let read = await engine { engine -> (on: Set<Account.ID>, unknown: Set<Account.ID>) in
            var (on, unknown): (Set<Account.ID>, Set<Account.ID>) = ([], [])
            for id in ids {
                do {
                    if try engine.screenerOn(accountId: id) { on.insert(id) }
                } catch {
                    unknown.insert(id)
                }
            }
            return (on, unknown)
        }
        guard let read else { return }
        let kept = changingGatekeeper.union(read.unknown)
        gatekeeperOn = read.on.subtracting(kept).union(gatekeeperOn.intersection(kept))
        gatekeeperUnknown = read.unknown
    }

    /// The account's switch in Settings: on for mail that comes from now on; off, what waited
    /// is in the inbox again. Refused, the switch goes back and it says so. Disk.
    func setGatekeeper(_ on: Bool, for account: Account.ID) async {
        guard gatekeeperOn.contains(account) != on, changingGatekeeper.insert(account).inserted else { return }
        if on { gatekeeperOn.insert(account) } else { gatekeeperOn.remove(account) }
        let done: Void? = await engine(for: account) { try $0.setScreener(accountId: account, on: on) }
        changingGatekeeper.remove(account)
        guard done != nil else {
            if on { gatekeeperOn.remove(account) } else { gatekeeperOn.insert(account) }
            alert = .failed(String(localized: "This setting could not be changed."))
            return
        }
        gatekeeperUnknown.remove(account)
        gatekeeperChanged()
        await loadWaitingMail()
        // MARK: Push: the extension cannot tell who waits (`pushTellsTooMuch`).
        await syncPush()
        await loadCachedCounts(account)
        await updateBadge()
        await showInbox()
    }
}
