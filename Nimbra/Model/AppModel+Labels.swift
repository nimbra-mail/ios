import Foundation
import NimbraCore

/// Labels (IMAP: folders): an account's list, made, renamed and deleted, put on a thread and
/// taken off (15 · Labels), and Move to. Each change shows at once and is put back when the
/// engine refuses it, as the Mac's `labels.rs` does.
extension AppModel {
    /// The account's labels, in the engine's order (Gmail's sorted by name).
    func labels(_ account: Account.ID?) -> [MailLabel] {
        guard let account else { return [] }
        var index = 0
        return (mailboxes[account] ?? []).compactMap { entry in
            guard entry.section == .labels, case .label(let id) = entry.mailbox else { return nil }
            defer { index += 1 }
            return MailLabel(id: id, name: entry.name ?? id, index: index, color: entry.color)
        }
    }

    /// The labels a thread has, by id (its rows carry their names).
    func labelIDs(of id: MailThread.ID) -> Set<String> {
        let names = Set(thread(id)?.labels ?? [])
        return Set(labels(id.account).filter { names.contains($0.name) }.map(\.id))
    }

    /// The account's labels fetched again, then its list of mailboxes, and the folders of
    /// the mailboxes shared with it (which that list leaves out). Network.
    func refreshLabels(_ account: Account.ID) async {
        let passwordEmail = self.account(account).flatMap { $0.kind == .imap ? $0.email : nil }
        let read = await engine(for: account) { engine -> ([NimbraCore.Label], [MailboxEntry], Bool) in
            let labels = try engine.labels(accountId: account)
            let roles = passwordEmail == nil ? nil : try? engine.roleFolders(accountId: account)
            let onGmail = passwordEmail.flatMap { email in roles.map { LabelDeletion.isGmail(email, roles: $0) } } ?? false
            return (labels, try engine.mailboxes(accountId: account), onGmail)
        }
        guard let (labels, boxes, onGmail) = read else { return }
        reached(account)
        mailboxes[account] = boxes
        sharedFolders[account] = SharedFolder.all(in: labels)
        labelsKeepingMail[account] = LabelDeletion.keepingMail(in: labels, onGmail: onGmail)
    }

    /// What deleting `label` does to the mail in it. A folder not known to keep its mail is
    /// said to take it along: the server deletes both.
    func deletion(of label: MailLabel, in account: Account.ID) -> LabelDeletion {
        switch self.account(account)?.kind {
        case .gmail: .gmailLabel
        case .jmap: .serverLabel
        case .imap, .microsoft, nil: labelsKeepingMail[account]?[label.id] ?? .folderWithMail
        }
    }

    /// A new label, unless one is called that already (in any case): then that one. A blank
    /// name makes none. Network.
    @discardableResult
    func createLabel(_ name: String, in account: Account.ID) async -> MailLabel? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let known = labels(account).first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return known
        }
        guard let made = await engine(for: account, report: true, work: { try $0.createLabel(accountId: account, name: name) }) else { return nil }
        reached(account)
        await loadMailboxes(account)
        show(Toast(icon: .tag, text: String(localized: "Created “\(made.name)”.")))
        return labels(account).first { $0.id == made.id } ?? MailLabel(id: made.id, name: made.name, index: 0, color: made.color)
    }

    /// Renames a label by its path, here and on the server: "Parent/Name" moves it inside
    /// Parent, a name without "/" to the top. The labels inside it move along, on every
    /// kind of account (the engine renames them, and lists the labels again). Whether it
    /// was renamed. Network.
    @discardableResult
    func renameLabel(_ label: MailLabel, to name: String, in account: Account.ID) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != label.name else { return false }
        let done: Void? = await engine(for: account, report: true) {
            try $0.renameLabel(accountId: account, labelId: label.id, name: name)
        }
        guard done != nil else { return false }
        reached(account)
        await loadMailboxes(account)
        renameOnThreads(label.name, to: name, in: account)
        return true
    }

    /// Deletes a label, and on some servers the mail in it (`LabelDeletion`). One already
    /// gone counts as deleted.
    /// Network.
    func deleteLabel(_ label: MailLabel, in account: Account.ID) async {
        let deletion = deletion(of: label, in: account)
        let done: Void? = await engine(for: account, report: true) { engine in
            do {
                try engine.deleteLabel(accountId: account, labelId: label.id)
            } catch NimbraError.NotFound {
                // Already gone: what was asked is done.
            }
        }
        guard done != nil else { return }
        reached(account)
        await loadMailboxes(account)
        listings[ListingKey(account: account, mailbox: .label(id: label.id))] = nil
        renameOnThreads(label.name, to: nil, in: account)
        show(Toast(icon: .tag, text: String(localized: deletion.done)))
    }

    /// Puts a label on a thread, or takes it off. Network.
    func toggleLabel(_ label: MailLabel, on id: MailThread.ID) async {
        let has = labelIDs(of: id).contains(label.id)
        let before = (listings, opened, searchResults)
        let found = foundCopies(of: id)
        let list = ListingKey(account: id.account, mailbox: .label(id: label.id))
        update(id) { thread in
            if has { thread.labels.removeAll { $0 == label.name } } else { thread.labels.append(label.name) }
        }
        if has {
            listings[list]?.threads.removeAll { $0.id == id }
            _ = leaveFound([id]) { $0 == list }
        }
        let done: Void? = await engine(for: id.account, report: true) {
            try $0.relabel(accountId: id.account, threadId: id.thread, add: has ? [] : [label.id], remove: has ? [label.id] : [])
        }
        guard done != nil else {
            (listings, opened, searchResults) = before
            giveBack(found)
            return
        }
        reached(id.account)
    }

    /// Move to a label: the label added and, from an inbox (the account's, a Split Inbox
    /// category, All inboxes), out of it. Network.
    func move(_ id: MailThread.ID, to label: MailLabel) async {
        let from = source(of: id)
        // MARK: Gatekeeper: moved, it waits no more.
        let waiting = waitingMail.first { $0.id == id }
        let before = (listings, opened, searchResults)
        let found = foundCopies(of: id)
        update(id) { thread in
            if !thread.labels.contains(label.name) { thread.labels.append(label.name) }
        }
        if from.isInboxLike { removeFromInboxes(id) }
        let done: Void? = await engine(for: id.account, report: true) {
            try $0.moveToLabel(accountId: id.account, threadId: id.thread, labelId: label.id, from: from)
        }
        guard done != nil else {
            (listings, opened, searchResults) = before
            giveBack(found)
            forgetLeft(id)
            await waitsAgain(waiting)
            return
        }
        reached(id.account)
        show(Toast(icon: .folder, text: String(localized: "Moved to “\(label.name)”.")))
        // A read while it was on its way still had it.
        if waiting != nil { await loadWaitingMail() }
    }

    /// The mailbox a thread is shown from, as the engine wants it for a move: an inbox when
    /// one shows it or it waits in Gatekeeper, else the first list that does, else Trash or
    /// Spam for one Search found there, else All Mail.
    func source(of id: MailThread.ID) -> Mailbox {
        let holding = shownIn(id)
        if holding.contains(where: { $0.mailbox.isInboxLike }) || isWaiting(id) { return .inbox }
        if let listed = holding.first(where: { $0.account == id.account }) { return listed.mailbox }
        let found = searchResults.first { $0.id == id }?.place
        return found == .trash || found == .spam ? found ?? .allMail : .allMail
    }

    /// Takes a thread out of the account's inboxes and All inboxes, and out of Gatekeeper (a
    /// move, Done).
    func removeFromInboxes(_ id: MailThread.ID) {
        for key in listings.keys where (key.account == id.account || key.isEveryAccount) && key.mailbox.isInboxLike {
            listings[key]?.threads.removeAll { $0.id == id }
        }
        let found = leaveFound([id]) { $0.mailbox.isInboxLike }
        noteLeft(id, from: found[id] ?? [])
        guard isWaiting(id) else { return }
        waitingRevision += 1
        waitingMail.removeAll { $0.id == id }
    }

    /// A label renamed, the labels inside it with it (or gone, with nil), on every thread
    /// of the account shown.
    private func renameOnThreads(_ old: String, to new: String?, in account: Account.ID) {
        for key in listings.keys where key.account == account || key.isEveryAccount {
            guard let threads = listings[key]?.threads else { continue }
            listings[key]?.threads = threads.map { thread in
                guard thread.id.account == account else { return thread }
                var thread = thread
                thread.labels = thread.labels.compactMap { name in
                    guard let new else { return name == old ? nil : name }
                    return LabelTree.renamed(name, from: old, to: new) ?? name
                }
                return thread
            }
        }
    }
}
