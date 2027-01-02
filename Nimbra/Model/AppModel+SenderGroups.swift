import Foundation
import NimbraCore

/// Group mail by sender: each list's groups, and what an open group holds, its sender's
/// older mail included.
extension AppModel {
    /// What a list's groups depend on besides its conversations.
    func groupOptions(_ key: ListingKey) -> GroupOptions {
        let isInbox = key == inboxKey
        return GroupOptions(
            unreadOnly: filter(for: key) == .unread,
            // Only the Inbox lists the starred first.
            starredApart: isInbox && deviceDefaults.string(forKey: InboxType.key) == InboxType.starredFirst.rawValue
        )
    }

    /// The Inbox's filter, which Show all takes along to the Starred list it opens.
    func filter(for key: ListingKey) -> InboxFilter {
        key == inboxKey || key == unreadStarred ? inboxFilter : .all
    }

    /// The conversations the list `key` shows, before grouping.
    func shownThreads(in key: ListingKey) -> [MailThread] {
        let threads = listings[key]?.threads ?? []
        return filter(for: key).apply(threads)
    }

    /// What open groups found beyond what `key` lists.
    private func found(in key: ListingKey) -> [MailThread] {
        groupSearches.filter { $0.key.key == key }.flatMap(\.value.found)
    }

    /// The lists `id` is shown in: those that loaded it, and those whose open group found it.
    func shownIn(_ id: MailThread.ID) -> Set<ListingKey> {
        var keys = Set(listings.filter { $0.value.threads.contains { $0.id == id } }.keys)
        for (ref, search) in groupSearches where search.found.contains(where: { $0.id == id }) { keys.insert(ref.key) }
        return keys
    }

    /// The groups of `threads`, as `key` lists them. The engine is asked once per change,
    /// not on each redraw.
    func senderGroups(in key: ListingKey, threads: [MailThread]) -> [SenderThreads] {
        guard preferences.groupBySender, let engine = host?.engine else { return [] }
        let input = GroupInput(threads: threads, found: found(in: key), options: groupOptions(key))
        if let kept = groupCache[key], kept.input == input { return kept.groups }
        var rows = input.threads
        if !input.found.isEmpty {
            let listed = Set(rows.map(\.id))
            rows = (rows + input.found.filter { !listed.contains($0.id) }).sorted { $0.date > $1.date }
        }
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let account = key.isEveryAccount ? nil : key.account
        let groups = engine.senderGroups(accountId: account, mailbox: key.mailbox, options: input.options, rows: rows.map(Self.groupingRow))
            .map { group in
                SenderThreads(sender: group.sender, threads: group.threads.compactMap { row in
                    byID[MailThread.ID(account: row.accountId ?? key.account, thread: row.id)]
                })
            }
        groupCache[key] = (input, groups)
        return groups
    }

    /// What the engine reads of a conversation to group it.
    private static func groupingRow(_ thread: MailThread) -> NimbraCore.ThreadRow {
        NimbraCore.ThreadRow(
            id: thread.id.thread, accountId: thread.id.account, sender: thread.sender?.name ?? "",
            senderAddress: thread.sender?.email, subject: thread.subject, snippet: "",
            timestampMs: thread.date.milliseconds, messageCount: UInt32(thread.messageCount),
            unread: thread.isUnread, starred: thread.isStarred, labels: [], participants: "", loaded: false,
            brandDomain: nil, authenticity: thread.authenticity, hasAttachments: false, draft: false,
            senders: thread.senders.map { NimbraCore.Person(name: $0.name, address: $0.email) },
            recipients: thread.recipients.map { NimbraCore.Person(name: $0.name, address: $0.email) },
            writtenTo: thread.writtenTo
        )
    }

    /// The list's rows: its conversations, a group's standing as one row.
    func entries(in key: ListingKey, threads: [MailThread]) -> [ListEntry] {
        guard preferences.groupBySender else { return threads.map(ListEntry.thread) }
        return listEntries(loaded: threads, groups: senderGroups(in: key, threads: threads), hasMore: listings[key]?.nextPage != nil)
    }

    /// The open group's conversations, newest first. One left stays listed, though the
    /// engine groups two or more.
    func members(of sender: String, in key: ListingKey, previous: [MailThread]) -> [MailThread] {
        let shown = shownThreads(in: key)
        if let group = senderGroups(in: key, threads: shown).first(where: { $0.sender == sender }) {
            return group.threads
        }
        let older = filter(for: key).apply(found(in: key))
        let current = Dictionary((shown + older).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return previous.compactMap { current[$0.id] }
    }

    /// Whom a group is with, as its conversations name them.
    func groupPerson(_ sender: String, in threads: [MailThread]) -> Person {
        let people = threads.lazy.flatMap { $0.senders + $0.recipients + [$0.sender].compactMap(\.self) }
        let matching = people.filter { $0.email.caseInsensitiveCompare(sender) == .orderedSame }
        return matching.first { !$0.name.isEmpty && $0.name != $0.email } ?? matching.first
            ?? Person(name: sender, email: sender, tone: .graphite)
    }

    // MARK: Older mail

    /// The accounts whose mailbox may hold mail the list `key` has not loaded.
    private func accountsToAsk(_ key: ListingKey) -> [Account.ID] {
        guard let listing = listings[key] else { return [] }
        // A list not heard from since launch may have more than it keeps.
        let may = listing.nextPage != nil || !listing.isFresh
        guard key.isEveryAccount else { return may ? [key.account] : [] }
        return accounts(with: key.mailbox).filter { account in
            if listsMessages(key.mailbox) { return everyMessagesNext[key.mailbox]?[account] != nil || !listing.isFresh }
            if key.mailbox == .inbox, let part = allInboxesParts[account] { return part.hasMore || !listing.isFresh }
            return may
        }
    }

    /// Whether the group's sender may have more mail than is shown: its count ends in "+".
    func hasOlderMail(_ ref: SenderGroupRef) -> Bool {
        // A search under the inbox's other filter says nothing about this one.
        if let search = groupSearches[ref], search.unreadOnly == groupOptions(ref.key).unreadOnly { return !search.ask.isEmpty }
        return !wholeGroups.contains(ref) && !accountsToAsk(ref.key).isEmpty
    }

    func openSenderGroup(_ ref: SenderGroupRef) {
        openGroup = ref
    }

    /// Back in the list: a search still under way no longer counts.
    func closeSenderGroup(in key: ListingKey) {
        guard let ref = openGroup, ref.key == key else { return }
        openGroup = nil
        groupSearches[ref]?.token = UUID()
        groupSearches[ref]?.isLoading = false
        if selection?.sender != nil { selection = nil }
    }

    /// A mail check of `key`: what closed groups found goes, except what a question names,
    /// Google's sign-in is up for or the Move to sheet is up for.
    func forgetFoundMail(_ key: ListingKey) {
        let kept = [openGroup, groupAsk?.ref, groupNeedsAccess?.ref, groupSigningIn, groupLabelling == nil ? nil : groupLabellingRef]
        for ref in groupSearches.keys where ref.key == key && !kept.contains(ref) { groupSearches[ref] = nil }
        wholeGroups = wholeGroups.filter { $0.key != key || $0 == openGroup }
    }

    /// Accounts added: every account's groups ask them for older mail too, also those read to
    /// their end.
    func askForOlderMail(ofAdded added: Set<Account.ID>) {
        guard !added.isEmpty else { return }
        wholeGroups = wholeGroups.filter { !$0.key.isEveryAccount }
        for (ref, search) in groupSearches where ref.key.isEveryAccount {
            let asked = Set(search.ask.map(\.account))
            let more = accounts(with: ref.key.mailbox).filter { added.contains($0) && !asked.contains($0) }
            guard !more.isEmpty else { continue }
            groupSearches[ref]?.ask += more.map { SenderGroupSearch.Page(account: $0) }
            // A page under way goes on to the next by itself.
            if !search.isLoading { groupSearches[ref]?.step += 1 }
        }
    }

    /// Scrolled to the end again: resting and offline accounts are asked anew.
    func wakeOlderMail(_ ref: SenderGroupRef) {
        guard let search = groupSearches[ref], search.isOffline || !search.resting.isEmpty else { return }
        groupSearches[ref]?.isOffline = false
        groupSearches[ref]?.resting = []
        groupSearches[ref]?.step += 1
    }

    /// Asks for one more page of the sender's conversations. Network.
    func loadOlderMail(_ ref: SenderGroupRef) async {
        guard preferences.groupBySender, let host, openGroup == ref else { return }
        let unreadOnly = groupOptions(ref.key).unreadOnly
        var search = groupSearches[ref] ?? SenderGroupSearch()
        if groupSearches[ref] == nil || search.unreadOnly != unreadOnly || search.restarts {
            if wholeGroups.contains(ref), !search.restarts { return }
            if search.unreadOnly != unreadOnly { search.found = [] }
            search.ask = accountsToAsk(ref.key).map { SenderGroupSearch.Page(account: $0) }
            search.unreadOnly = unreadOnly
            search.restarts = false
            search.resting = []
            search.token = UUID()
            search.isLoading = false
        }
        guard !search.isLoading, let page = search.next else {
            groupSearches[ref] = search
            return
        }
        search.isLoading = true
        groupSearches[ref] = search
        let token = search.token
        // A late answer too: the search is no longer under way.
        defer {
            if groupSearches[ref]?.token == token { groupSearches[ref]?.isLoading = false }
        }
        let generations = (rowsGeneration, spaceGeneration)
        func isCurrent() -> Bool {
            groupSearches[ref]?.token == token && generations == (rowsGeneration, spaceGeneration)
        }
        // After the actions under way: the server's pages move as conversations leave.
        await bulkTail?.value
        do throws(MailError) {
            let answer = try await host.call {
                try $0.senderThreads(accountId: page.account, mailbox: ref.key.mailbox, address: ref.sender, unreadOnly: unreadOnly, page: page.next)
            }
            guard isCurrent() else { return }
            reached(page.account)
            add(answer, from: page.account, to: ref)
        } catch {
            guard isCurrent() else { return }
            switch error {
            case .offline:
                isOffline = true
                groupSearches[ref]?.isOffline = true
            case .busy:
                let limited = (groupSearches[ref]?.limited ?? 0) + 1
                groupSearches[ref]?.limited = limited
                try? await Task.sleep(for: .seconds(min(1 << min(limited, 6), 60)))
                guard isCurrent() else { return }
                groupSearches[ref]?.step += 1
            default:
                handle(error, account: page.account, report: true)
                groupSearches[ref]?.resting.insert(page.account)
                groupSearches[ref]?.step += 1
            }
        }
    }

    private func add(_ answer: ThreadPage, from account: Account.ID, to ref: SenderGroupRef) {
        guard var search = groupSearches[ref], let at = search.ask.firstIndex(where: { $0.account == account }) else { return }
        let names = labelNames(account)
        let got = answer.threads.map { MailThread(row: $0, account: account, labelNames: names) }
        var seen = Set((listings[ref.key]?.threads ?? []).map(\.id)).union(search.found.map(\.id))
        search.found += keepingOutLeft(got, in: ref.key, fresh: false).filter { seen.insert($0.id).inserted }
        search.limited = 0
        if let next = answer.nextPage {
            search.ask[at].next = next
            // An empty page: the next one waits for a scroll.
            if answer.threads.isEmpty { search.resting.insert(account) }
        } else {
            search.ask.remove(at: at)
        }
        search.isLoading = false
        if search.next != nil { search.step += 1 }
        groupSearches[ref] = search
        if search.ask.isEmpty, !search.unreadOnly { wholeGroups.insert(ref) }
    }

    /// Conversations left the lists `picks` chooses: out of what was found there too.
    func leaveFound(_ ids: Set<MailThread.ID>, from picks: (ListingKey) -> Bool) -> [MailThread.ID: [ListingKey]] {
        var from: [MailThread.ID: [ListingKey]] = [:]
        for (ref, search) in groupSearches where picks(ref.key) {
            for thread in search.found where ids.contains(thread.id) { from[thread.id, default: []].append(ref.key) }
            groupSearches[ref]?.found.removeAll { ids.contains($0.id) }
            if ids.contains(where: { $0.account == ref.key.account || ref.key.isEveryAccount }) { groupSearches[ref]?.restarts = true }
        }
        return from
    }

    /// `id` as each group's search has it, for `giveBack`.
    func foundCopies(of id: MailThread.ID) -> [SenderGroupRef: MailThread] {
        groupSearches.compactMapValues { $0.found.first { $0.id == id } }
    }

    /// Back in the groups that found it, as it was. Only the conversation: a search may
    /// have gone on meanwhile, and one forgotten since stays so.
    func giveBack(_ copies: [SenderGroupRef: MailThread]) {
        for (ref, thread) in copies {
            if let index = groupSearches[ref]?.found.firstIndex(where: { $0.id == thread.id }) {
                groupSearches[ref]?.found[index] = thread
            } else {
                groupSearches[ref]?.found.append(thread)
            }
        }
    }

    /// The lists `picks` chooses are of other accounts now, or gone: what their groups found
    /// goes, and what was asked about them.
    func forgetSenderGroups(in picks: (ListingKey) -> Bool) {
        groupSearches = groupSearches.filter { !picks($0.key.key) }
        groupRows = groupRows.filter { !picks($0.key.key) }
        wholeGroups = wholeGroups.filter { !picks($0.key) }
        if let ref = groupAsk?.ref, picks(ref.key) { groupAsk = nil }
        if let ref = groupNeedsAccess?.ref, picks(ref.key) { groupNeedsAccess = nil }
        if let ref = groupLabellingRef, picks(ref.key) { groupLabelling = nil }
    }

    func forgetSenderGroups() {
        groupSearches = [:]
        groupRows = [:]
        wholeGroups = []
        groupCache = [:]
        openGroup = nil
        groupAsk = nil
        groupNeedsAccess = nil
        groupLabelling = nil
    }
}
