import Foundation
import NimbraCore

/// The Home Screen widgets, as the Mac's: unread mail, the accounts, and the newest mail of
/// every inbox. The app writes what they show (`WidgetSnapshot`) each time the badge is set
/// again, and as it leaves the screen; they never run the engine. Like the badge, they leave
/// out muted accounts, and those of a Space kept off it unless they are set to that Space.
extension AppModel {
    /// The most conversations kept of each account: a large widget's, and the next one.
    nonisolated private static let widgetRows = 7

    // MARK: What they show

    /// Writes what the widgets show now, from the device. Disk.
    func updateWidgets() async {
        guard host != nil else { return }
        widgetRevision += 1
        guard !accounts.isEmpty else {
            // Not while they are still being listed.
            if phase == .welcome { widgetStore.show(nil) }
            return
        }
        let revision = widgetRevision
        let isUsed = await widgetStore.isUsed()
        guard revision == widgetRevision else { return }
        guard isUsed else {
            // Nothing of the mail is kept for no widget, but for what is still to be done.
            if widgetStore.snapshot?.pending.isEmpty != false { widgetStore.show(nil) }
            return
        }
        // iOS started the app in the background: whether mail is listed by conversation is not
        // known yet, and Done on one is not Done on an email.
        if !hasReadPreferences {
            guard await loadPreferences(), revision == widgetRevision else { return }
        }
        let counted = accounts.filter { account in
            notifies(account.id) && !account.isOff && !signedOut.contains(account.id)
        }
        let ids = counted.map(\.id)
        // Listed one by one, messages are not kept on the device: as listed last.
        var listed: [Account.ID: [MailThread]] = [:]
        if listsMessages(.inbox) {
            for id in ids {
                let threads = (listings[ListingKey(account: id, mailbox: .inbox)] ?? listings[.allInboxes])?.threads
                listed[id] = threads.map { Array($0.filter { $0.id.account == id }.prefix(Self.widgetRows)) }
            }
        }
        let stored = widgetStore.snapshot
        var hidden = Set(leftInbox.keys)
        hidden.formUnion(stored?.pending.map(\.id) ?? [])
        hidden.formUnion(stored?.gone.map(\.id) ?? [])
        let asked = WidgetMail.Asked(
            accounts: ids, most: Self.widgetRows, hidden: hidden,
            listed: listed.values.joined().map { .init(account: $0.id.account, thread: $0.id.thread) },
            hadKey: Set(stored?.accounts.filter(\.mayDecrypt).map(\.id) ?? [])
        )
        guard let kept = await engine(work: { WidgetMail(engine: $0, asked: asked) }), revision == widgetRevision else { return }

        // Read only now, as a button may have been tapped meanwhile.
        let before = widgetStore.snapshot
        var rows: [WidgetSnapshot.Conversation] = []
        var isListed = counted.isEmpty
        for id in ids {
            if listsMessages(.inbox) {
                rows += listed[id]?.map { thread in
                    Self.widgetRow(thread, sealed: kept.withheld.contains(.init(account: id, thread: thread.id.thread)), color: nil)
                } ?? before?.conversations.filter { $0.id.account == id } ?? []
                isListed = isListed || listed[id] != nil || before != nil
            } else {
                let mail = kept.rows[id] ?? []
                rows += mail.map { Self.widgetRow(MailThread(row: $0.row, account: id), sealed: $0.isWithheld, color: $0.color) }
                isListed = isListed || !mail.isEmpty || firstSyncStore.hasLoaded(id)
            }
        }
        // An inbox still on its way for the first time is not an empty one.
        guard isListed else {
            if before?.pending.isEmpty != false { widgetStore.show(nil) }
            return
        }

        let gone = goneFromWidgets(before?.gone ?? [], rows: rows, asked: hidden)
        rows.removeAll { row in gone.contains { $0.id == row.id } }

        let names = WidgetAccountNames.of(counted.map { ($0.nickname, $0.email) })
        var snapshot = WidgetSnapshot()
        snapshot.accounts = zip(counted, names).map { account, name in
            WidgetSnapshot.Account(
                id: account.id, name: distinctName(account), short: name.short, letter: name.letter,
                unread: kept.unread[account.id] ?? 0, color: accountStripe(account.id),
                space: space(of: account.id)?.id, isAside: space(of: account.id).map { $0.muted || $0.hiddenFromBadge } ?? false,
                mayDecrypt: kept.mayDecrypt.contains(account.id)
            )
        }
        snapshot.spaces = spaces.map { WidgetSnapshot.Space(id: $0.id, name: $0.name, icon: $0.icon, color: $0.color) }
        snapshot.unread = kept.badge ?? snapshot.accounts.reduce(0) { $0 + ($1.isAside ? 0 : $1.unread) }
        snapshot.conversations = rows.sorted { $0.date > $1.date }
        snapshot.newest = before?.newest.filter { ids.contains($0.key) } ?? [:]
        for row in rows { snapshot.newest[row.id.account] = max(row.date, snapshot.newest[row.id.account] ?? .distantPast) }
        snapshot.held = before?.held.flatMap { held in accounts.contains { $0.id == held.id.account } ? held : nil }
        snapshot.leaving = before?.leaving.filter { held in accounts.contains { $0.id == held.id.account } } ?? []
        snapshot.gone = gone
        widgetStore.show(snapshot)
    }

    /// The conversations that left an inbox here lately, and when.
    private var leftInbox: [WidgetSnapshot.Conversation.ID: Date] {
        var gone: [WidgetSnapshot.Conversation.ID: Date] = [:]
        for entry in left where entry.key.mailbox == .inbox {
            gone[.init(account: entry.id.account, thread: entry.id.thread)] = entry.at
        }
        return gone
    }

    /// Those of `rows`, as the engine keeps them, that have left the inbox. One stays out until
    /// the engine no longer lists it (it was `asked` about), newer mail comes to it, it is
    /// brought back, or the server still lists it well after.
    private func goneFromWidgets(
        _ before: [WidgetSnapshot.Gone], rows: [WidgetSnapshot.Conversation], asked: Set<WidgetSnapshot.Conversation.ID>
    ) -> [WidgetSnapshot.Gone] {
        let listed = Dictionary(rows.map { ($0.id, $0.date) }, uniquingKeysWith: max)
        var gone = before.filter { !widgetReturns.contains(MailThread.ID(account: $0.id.account, thread: $0.id.thread)) }
        for (id, since) in leftInbox where !gone.contains(where: { $0.id == id }) {
            // Newer mail came to it since: it is back.
            if let date = listed[id], date <= since { gone.append(.init(id: id, date: date, since: since)) }
        }
        widgetReturns = []
        return gone.filter { entry in
            guard accounts.contains(where: { $0.id == entry.id.account }) else { return false }
            guard let date = listed[entry.id] else { return !asked.contains(entry.id) }
            let refreshed = inboxCurrentSince[entry.id.account] ?? .distantPast
            return date <= entry.date && refreshed < entry.since.addingTimeInterval(Self.leftKept)
        }
        .sorted { ($0.since, $0.id.thread) < ($1.since, $1.id.thread) }
    }

    /// Nothing of the mail just cleared stays in the widgets, nor comes back with a look begun
    /// before: an account's, or every account's.
    func forgetWidgetMail(of account: Account.ID? = nil) {
        widgetRevision += 1
        guard let account else { return widgetStore.show(nil) }
        guard var snapshot = widgetStore.snapshot else { return }
        snapshot.conversations.removeAll { $0.id.account == account }
        snapshot.newest[account] = nil
        widgetStore.show(snapshot)
    }

    /// In the background: brings up to date the inboxes a check found changed and nothing
    /// listed again since, so that the widgets have the new mail also without notifications.
    /// Network, only for those, and only with a widget to show them.
    func listChangedInboxes() async {
        guard await widgetStore.isUsed() else { return }
        for account in accounts.map(\.id) {
            guard !Task.isCancelled else { return }
            guard let changed = inboxChangedSince[account], (inboxCurrentSince[account] ?? .distantPast) < changed else { continue }
            if let key = shownInbox(of: account) { await refresh(key) }
        }
    }

    private static func widgetRow(_ thread: MailThread, sealed: Bool, color: String?) -> WidgetSnapshot.Conversation {
        let sender = thread.shownSender(drafts: false)
        let person = thread.sender ?? Person(name: sender, email: "")
        let stops = color.flatMap(Tone.stops(picked:)) ?? person.tone.stops
        return WidgetSnapshot.Conversation(
            id: .init(account: thread.id.account, thread: thread.id.thread), sender: sender,
            subject: sealed ? "" : thread.shownSubject, date: thread.date, isUnread: thread.isUnread,
            initials: person.initials, tone: [stops.top, stops.bottom].map { String(format: "#%06x", $0) }
        )
    }

    // MARK: Done and Undo

    /// Done on a conversation of the Inbox widget, or its Undo. It leaves the widget at once,
    /// and is archived a little later (`WidgetSnapshot.Held`), or as another is done: once an
    /// archived conversation has moved on the server, bringing it back can fail. iOS started
    /// the app for it, or not; it is kept with what the widgets show, so an app that iOS ends
    /// meanwhile does it the next time it runs.
    func widgetPressed(_ id: WidgetSnapshot.Conversation.ID, undoes: Bool) async {
        guard var snapshot = widgetStore.snapshot else { return }
        if undoes {
            guard snapshot.held?.id == id else { return }
            snapshot.held = nil
            widgetStore.show(snapshot)
            return
        }
        guard !snapshot.pending.contains(where: { $0.id == id }), let row = snapshot.conversations.first(where: { $0.id == id }) else { return }
        // Undo is for the last one.
        if let before = snapshot.held { snapshot.leaving.append(before) }
        let held = WidgetSnapshot.Held(id: id, sender: row.sender, isUnread: row.isUnread, since: clock.now(), date: row.date)
        snapshot.held = held
        widgetStore.show(snapshot)

        let task = BackgroundTaskToken(name: "Finishing what a widget asked")
        Task {
            await archiveLeaving()
            try? await clock.sleep(.seconds(WidgetSnapshot.Held.lasts))
            if widgetStore.snapshot?.held == held { await carryOutPress() }
            task.end()
        }
    }

    /// Does what is still held now: its time is over, or the app is in front.
    func carryOutPress() async {
        if var snapshot = widgetStore.snapshot, let held = snapshot.held {
            snapshot.held = nil
            snapshot.leaving.append(held)
            widgetStore.show(snapshot)
        }
        await archiveLeaving()
    }

    /// Does what an app that iOS ended left, once nothing offers its Undo any more.
    func carryOutLeftPress() async {
        if let held = widgetStore.snapshot?.held, clock.now().timeIntervalSince(held.since) > WidgetSnapshot.Held.lasts {
            await carryOutPress()
        } else {
            await archiveLeaving()
        }
    }

    private func archiveLeaving() async {
        for held in widgetStore.snapshot?.leaving ?? [] {
            guard !Task.isCancelled else { return }
            // Another run may have done it since.
            guard widgetStore.snapshot?.leaving.contains(held) == true else { continue }
            guard widgetPressesUnderWay.insert(held.id).inserted else { continue }
            await archive(held)
            widgetPressesUnderWay.remove(held.id)
        }
    }

    /// As Done on a notification (`answerNotification`). Kept until the engine has answered;
    /// refused, the conversation is back in the widget, as when mail came to it after Done.
    private func archive(_ held: WidgetSnapshot.Held) async {
        let id = MailThread.ID(account: held.id.account, thread: held.id.thread)
        // The Keychain is still locked, say: the next time.
        do throws(MailError) { try await openEngine() } catch { return }
        if accounts.isEmpty { await reloadAccounts() }
        // Long after, in an app started again: the inbox may have a reply nobody has seen.
        let isLate = clock.now().timeIntervalSince(held.since) > WidgetSnapshot.Held.late
        let outcome = await engine(for: id.account) { engine -> Bool in
            _ = try? engine.wakeDue(accountId: id.account)
            if isLate { _ = try? engine.refreshMailbox(accountId: id.account, mailbox: .inbox) }
            let row = (try? engine.cachedThreads(accountId: id.account, mailbox: .inbox))?.first { $0.id == id.thread }
            if let shown = held.date, let row, MailThread(row: row, account: id.account).date > shown { return false }
            _ = try engine.apply(accountId: id.account, threadId: id.thread, action: .done)
            return true
        }
        // Cut short, it may not have been asked at all.
        if outcome == nil, Task.isCancelled { return }
        if var snapshot = widgetStore.snapshot {
            snapshot.leaving.removeAll { $0 == held }
            if outcome == true {
                snapshot.gone.removeAll { $0.id == held.id }
                snapshot.gone.append(.init(id: held.id, date: held.date ?? clock.now(), since: clock.now()))
                snapshot = snapshot.without(held.id, isUnread: held.isUnread)
            }
            widgetStore.show(snapshot)
        }
        if outcome == false { await updateWidgets() }
        if outcome == true {
            remove(id)
            widgetReturns.remove(id)
            // Sets the badge again, and so the widgets.
            await withdrawNotifications(of: [id])
        }
        await flush()
    }

    // MARK: Links

    /// A tap on a widget: the inbox, an account's, or a conversation, with a reply begun when
    /// it says so, unless a message is being written already.
    func openWidgetLink(_ url: URL) {
        openingLink?.cancel()
        openingLink = nil
        guard phase != .launching else {
            waitingLink = url
            return
        }
        waitingLink = nil
        guard phase == .signedIn, let link = WidgetLink(url) else { return }
        openingLink = Task {
            switch link {
            case .inbox:
                isSearching = false
                showsSettings = false
                asksForInbox += 1
            case .space(let id):
                guard hasSpaces, spaces.contains(where: { $0.id == id }) else { return }
                await switchSpace(id)
                guard !Task.isCancelled else { return }
                isSearching = false
                showsSettings = false
                asksForInbox += 1
            case .account(let id):
                guard accounts.contains(where: { $0.id == id }) else { return }
                await showSpace(of: id)
                guard !Task.isCancelled else { return }
                isSearching = false
                showsSettings = false
                showAccount(id)
                asksForInbox += 1
            case .conversation(let id, let replies):
                guard accounts.contains(where: { $0.id == id.account }) else { return }
                let thread = MailThread.ID(account: id.account, thread: id.thread)
                await openLinked(thread)
                guard replies, !Task.isCancelled, composer == nil else { return }
                await startAnswer(.reply, to: thread)
            }
        }
    }
}

/// The mail the widgets show, as the device keeps it. Disk.
private nonisolated struct WidgetMail: Sendable {
    nonisolated struct Asked: Sendable {
        let accounts: [Account.ID]
        /// Conversations of each account, besides those `hidden`.
        let most: Int
        /// Done, or gone from the inbox: they take no other's place.
        let hidden: Set<WidgetSnapshot.Conversation.ID>
        /// Those the app lists itself, to know which to withhold.
        let listed: [WidgetSnapshot.Conversation.ID]
        /// The accounts that had a key: it may be removed since, and what it decrypted kept.
        let hadKey: Set<Account.ID>
    }

    nonisolated struct Row: Sendable {
        let row: NimbraCore.ThreadRow
        /// What the list says of it may have been decrypted: as in a notification
        /// (`MailNotification.withholding`), only who wrote it shows.
        let isWithheld: Bool
        /// The colour picked behind the sender's initials.
        let color: String?
    }

    var rows: [Account.ID: [Row]] = [:]
    var unread: [Account.ID: Int] = [:]
    var withheld: Set<WidgetSnapshot.Conversation.ID> = []
    /// The accounts with a key or a certificate, now or before.
    var mayDecrypt: Set<Account.ID>
    /// The app icon's number; nil when it is off, and counts nothing.
    var badge: Int?

    init(engine: any MailEngine, asked: Asked) {
        mayDecrypt = asked.hadKey
        if engine.preferences().badge { badge = (try? engine.badgeCount()).map(Int.init) }
        for id in asked.accounts {
            // A key that cannot be read may be there.
            let hasKey = (try? engine.openpgpKey(accountId: id) != nil || engine.smimeCertificate(accountId: id) != nil) ?? true
            if hasKey { mayDecrypt.insert(id) }
        }
        let mayDecrypt = mayDecrypt
        func isWithheld(_ account: Account.ID, _ thread: String) -> Bool {
            switch MailNotification.Reading((try? engine.cachedThread(accountId: account, threadId: thread)) ?? nil) {
            case .clear: false
            case .sealed: true
            // Not kept, it can only have been decrypted with a key.
            case .unknown: mayDecrypt.contains(account)
            }
        }
        for id in asked.accounts {
            unread[id] = (try? engine.cachedCounts(accountId: id))?.first { $0.labelId == "INBOX" }.map { Int($0.unread) } ?? 0
            let inbox = (try? engine.cachedThreads(accountId: id, mailbox: .inbox)) ?? []
            func isHidden(_ row: NimbraCore.ThreadRow) -> Bool { asked.hidden.contains(.init(account: id, thread: row.id)) }
            let shown = Array(inbox.filter { !isHidden($0) }.prefix(asked.most)) + inbox.filter(isHidden)
            rows[id] = shown.map { row in
                Row(row: row, isWithheld: isWithheld(id, row.id), color: row.senderAddress.flatMap { engine.avatarColor(address: $0) })
            }
        }
        withheld = Set(asked.listed.filter { isWithheld($0.account, $0.thread) })
    }
}
