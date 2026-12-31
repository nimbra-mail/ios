import Foundation
import NimbraCore

/// Search, as the Mac's finder: the account shown, or every account of the Space from All
/// inboxes, what the device has listed at once, then the servers' results (Gmail's search
/// words, or text for an account with its own servers) merged in, a page more as the list is
/// scrolled.
extension AppModel {
    /// The threads listed on the device whose sender, subject or snippet has every word
    /// typed and passes the filters, newest first. Words with a colon (`from:`, `is:unread`)
    /// are the server's.
    func localMatches(
        _ query: String, in account: Account.ID, filters: SearchFilters = SearchFilters(), limit: Int = 8
    ) -> [MailThread] {
        let words = query.split(whereSeparator: \.isWhitespace).filter { !$0.contains(":") }
        guard !words.isEmpty || !filters.isEmpty else { return [] }
        let now = clock.now()
        var seen = Set<MailThread.ID>()
        let anywhere = filters.anywhere || SearchAnywhere.isIn(query)
        let threads = listings
            .filter { ($0.key.account == account || $0.key.isEveryAccount) && (anywhere || !isBin($0.key)) }
            .flatMap(\.value.threads)
            // Only rows of the kind the server's results are: conversations, or messages.
            .filter { $0.id.account == account && $0.id.isMessage == searchesMessages && seen.insert($0.id).inserted }
        return threads
            .filter { thread in
                guard filters.allows(thread, now: now), anywhere || (thread.place != .trash && thread.place != .spam) else { return false }
                let people = [thread.sender].compactMap(\.self) + thread.senders + thread.recipients
                let names = people.flatMap { [$0.name, $0.email] }
                let text = (names + [thread.subject, thread.snippet]).joined(separator: " ")
                return words.allSatisfy { text.localizedStandardContains($0) }
            }
            .sorted { $0.date > $1.date }
            .prefix(limit)
            .map(\.self)
    }

    /// The same in several accounts, newest first: up to `limit` from each.
    func localMatches(
        _ query: String, in accounts: [Account.ID], filters: SearchFilters = SearchFilters(), limit: Int = 8
    ) -> [MailThread] {
        accounts.flatMap { localMatches(query, in: $0, filters: filters, limit: limit) }.sorted { $0.date > $1.date }
    }

    /// Search finds messages, one a row, as the lists show them.
    var searchesMessages: Bool { !preferences.conversations }

    /// A page of the server's results: conversations, or messages. Network.
    private func searched(_ query: String, in account: Account.ID, page: String?) async -> ThreadPage? {
        let messages = searchesMessages
        return await engine(for: account) { engine in
            messages ? try engine.searchMessages(accountId: account, query: query, page: page, limit: 30)
                : try engine.search(accountId: account, query: query, page: page, limit: 30)
        }
    }

    /// Whether the results that do not say (Gmail's) have files attached, asked apart from
    /// them as the lists' are (`askAttachmentFlags`), with the same search. A failure leaves
    /// them without a paperclip. Network.
    private func askFoundFiles(_ query: String, in account: Account.ID, of rows: [NimbraCore.ThreadRow]) async {
        let unknown = rows.filter { $0.hasAttachments == nil }
        guard !unknown.isEmpty, self.account(account)?.kind == .gmail, let host else { return }
        for start in stride(from: 0, to: unknown.count, by: Self.attachmentRun) {
            let run = unknown[start..<min(start + Self.attachmentRun, unknown.count)]
            let ids = run.map(\.id)
            let newest = run.map(\.timestampMs).max() ?? 0
            guard !Task.isCancelled, let facts = try? await host.call({
                try $0.searchAttachmentFacts(accountId: account, query: query, threadIds: ids, newestMs: newest)
            }) else { return }
            let files = Dictionary(zip(ids, facts.map(\.files)), uniquingKeysWith: { first, _ in first })
            searchResults = searchResults.map { thread in
                guard thread.id.account == account, thread.hasAttachments == nil, let has = files[thread.id.thread] else { return thread }
                var thread = thread
                thread.hasAttachments = has
                return thread
            }
        }
    }

    /// The account Search looks in: a Find related search's thread's, else the one shown
    /// (none in an empty Space).
    var searchedAccount: Account.ID? { searchAccount ?? (isInEmptySpace ? nil : accountID) }

    /// The accounts Search looks in: the one picked, else every account of the Space where
    /// All inboxes is shown, else the account shown.
    var searchedAccounts: [Account.ID] {
        if searchAccount == nil, searchesEveryAccount { return spaceAccounts.map(\.id) }
        return [searchedAccount].compactMap(\.self)
    }

    /// Whether Search looks in every account of the Space unless one is picked.
    var searchesEveryAccount: Bool {
        (searchesAllAccounts || isInboxMerged || showsEveryAccount) && spaceAccounts.count > 1
    }

    /// Search's account chips: one account, or every one of the Space (nil).
    func pickSearchAccount(_ account: Account.ID?) {
        searchAccount = account
        searchesAllAccounts = account == nil
    }

    /// Search closed: the next one starts in the accounts shown.
    func forgetSearchAccount() {
        searchAccount = nil
        searchesAllAccounts = false
    }

    /// Opens Search on `related` mail of a thread (Find related, as on the Mac), in the
    /// thread's account. Nothing for a thread without what it needs.
    func findRelated(_ related: RelatedMail, of id: MailThread.ID, person: String? = nil) {
        guard let thread = thread(id),
              let query = related.query(person: person ?? relatedPerson(of: thread), subject: thread.subject) else { return }
        searchAccount = id.account == accountID && !searchesEveryAccount ? nil : id.account
        // The subject its encryption hid is searched for, never kept in the recent searches.
        let isHidden = related == .subject && thread.messages.contains { $0.protectedSubject != nil }
        searchRequest = SearchRequest(query: query, isKept: !isHidden)
        isSearching = true
    }

    /// The person a thread's related mail is about (`RelatedMail.person`): its sender
    /// unless that is the user, else the first other person on it.
    func relatedPerson(of thread: MailThread) -> String? {
        RelatedMail.person(
            sender: thread.sender?.email, others: thread.participants.map(\.email), isOwn: isOwnAddress
        )
    }

    /// Searches the accounts Search looks in: the device's matches at once, then each
    /// server's first page as it comes, narrowed by `filters`. An account that fails leaves
    /// the others' results, and is in `searchFailed`. Network.
    func find(_ typed: String, filters: SearchFilters = SearchFilters()) async {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        let accounts = searchedAccounts
        searchRun += 1
        searchNextPages = [:]
        searchFailed = []
        isFinding = false
        guard !accounts.isEmpty, !typed.isEmpty || !filters.isEmpty else {
            searchResults = []
            return
        }
        searchResults = localMatches(typed, in: accounts, filters: filters)
        guard SearchWords.asksServer(typed, filters: filters) else { return }
        await find(filters.query(typed), from: accounts.map { (account: $0, page: nil) })
    }

    /// The next page of results of each account that has one. Network.
    func findMore(_ typed: String, filters: SearchFilters = SearchFilters()) async {
        guard !searchNextPages.isEmpty, !isFinding else { return }
        let query = filters.query(typed.trimmingCharacters(in: .whitespaces))
        await find(query, from: searchNextPages.map { (account: $0.key, page: $0.value) })
    }

    /// Asks each account for its page (nil: the first), side by side. Network.
    private func find(_ query: String, from pages: [(account: Account.ID, page: String?)]) async {
        let run = searchRun
        isFinding = true
        defer { if run == searchRun { isFinding = false } }
        let found = await withTaskGroup(
            of: (Account.ID, [NimbraCore.ThreadRow]).self, returning: [Account.ID: [NimbraCore.ThreadRow]].self
        ) { group in
            for (account, page) in pages {
                group.addTask { (account, await self.listFound(query, in: account, page: page, run: run)) }
            }
            var found: [Account.ID: [NimbraCore.ThreadRow]] = [:]
            for await (account, rows) in group { found[account] = rows }
            return found
        }
        guard run == searchRun else { return }
        isFinding = false
        for (account, rows) in found { await askFoundFiles(query, in: account, of: rows) }
    }

    /// Asks one account for a page and lists what it has among the results, newest first.
    /// The rows listed: none when it failed (its results end there), or when another search
    /// or list took this one's place. Network.
    private func listFound(_ query: String, in account: Account.ID, page: String?, run: Int) async -> [NimbraCore.ThreadRow] {
        let (space, generation) = (spaceGeneration, rowsGeneration)
        let got = await searched(query, in: account, page: page)
        // Search closed, or asks for something else: a first page is dropped. The row that
        // asks for a next page leaves the list as it does, so that one lands all the same.
        guard run == searchRun, space == spaceGeneration, generation == rowsGeneration,
              page != nil || !Task.isCancelled else { return [] }
        searchNextPages[account] = got?.nextPage
        guard let got else {
            searchFailed.insert(account)
            return []
        }
        reached(account)
        let names = labelNames(account)
        let rows = got.threads.map { MailThread(row: $0, account: account, labelNames: names) }
        let known = Set(rows.map(\.id))
        searchResults = (rows + searchResults.filter { !known.contains($0.id) }).sorted { $0.date > $1.date }
        return got.threads
    }
}

/// A search asked for from elsewhere: its words, and an id of its own, so the same search
/// asked for twice runs twice.
nonisolated struct SearchRequest: Equatable, Sendable {
    let query: String
    /// Whether it may be kept in the recent searches.
    var isKept = true
    let id = UUID()
}

/// What search words typed by hand (`from:`, `is:unread`) mean for the search: the engine
/// understands them for every account, Gmail's own search or IMAP criteria (core 0.1.5).
nonisolated enum SearchWords {
    /// Whether what is typed ends in a search word still without its value (`from:`): there is
    /// nothing to look for yet.
    static func awaitsValue(_ typed: String) -> Bool {
        guard let last = typed.split(whereSeparator: \.isWhitespace).last?.lowercased() else { return false }
        return ["from:", "to:", "cc:", "bcc:", "with:", "subject:"].contains(last)
    }

    /// Whether there is enough to ask the server: one letter is too little by itself, and so
    /// is a search word without its value.
    static func asksServer(_ typed: String, filters: SearchFilters) -> Bool {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        return !awaitsValue(typed) && (typed.count >= 2 || !filters.isEmpty)
    }
}
