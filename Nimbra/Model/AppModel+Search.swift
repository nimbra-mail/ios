import Foundation
import NimbraCore

/// Search, as the Mac's finder: the account shown, what the device has listed at once, then
/// the server's results (Gmail's search words, or text for an account with its own
/// servers) merged in, a page more as the list is scrolled.
extension AppModel {
    /// The threads listed on the device whose sender, subject or snippet has every word
    /// typed, newest first. Words with a colon (`from:`, `is:unread`) are the server's.
    func localMatches(_ query: String, in account: Account.ID, limit: Int = 8) -> [MailThread] {
        let words = query.split(whereSeparator: \.isWhitespace).filter { !$0.contains(":") }
        guard !words.isEmpty else { return [] }
        var seen = Set<MailThread.ID>()
        let threads = listings
            .filter { $0.key.account == account || $0.key.isEveryAccount }
            .flatMap(\.value.threads)
            // Only rows of the kind the server's results are: conversations, or messages.
            .filter { $0.id.account == account && $0.id.isMessage == searchesMessages && seen.insert($0.id).inserted }
        return threads
            .filter { thread in
                let people = [thread.sender].compactMap(\.self) + thread.senders + thread.recipients
                let names = people.flatMap { [$0.name, $0.email] }
                let text = (names + [thread.subject, thread.snippet]).joined(separator: " ")
                return words.allSatisfy { text.localizedStandardContains($0) }
            }
            .sorted { $0.date > $1.date }
            .prefix(limit)
            .map(\.self)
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

    /// Opens Search on `related` mail of a thread (Find related, as on the Mac), in the
    /// thread's account. Nothing for a thread without what it needs.
    func findRelated(_ related: RelatedMail, of id: MailThread.ID, person: String? = nil) {
        guard let thread = thread(id),
              let query = related.query(person: person ?? relatedPerson(of: thread), subject: thread.subject) else { return }
        searchAccount = id.account == accountID ? nil : id.account
        searchRequest = SearchRequest(query: query)
        isSearching = true
    }

    /// The person a thread's related mail is about (`RelatedMail.person`): its sender
    /// unless that is the user, else the first other person on it.
    func relatedPerson(of thread: MailThread) -> String? {
        RelatedMail.person(
            sender: thread.sender?.email, others: thread.participants.map(\.email), isOwn: isOwnAddress
        )
    }

    /// Searches the account shown (or a Find related search's): the device's matches at
    /// once, then the server's first page, in Trash and Spam too when `anywhere`. Network.
    func find(_ typed: String, anywhere: Bool = false) async {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        let query = SearchAnywhere.query(typed, anywhere: anywhere)
        guard let account = searchedAccount, !typed.isEmpty else {
            searchResults = []
            searchNextPage = nil
            isFinding = false
            return
        }
        let local = localMatches(typed, in: account)
        searchResults = local
        searchNextPage = nil
        // One letter is too little to ask the server about.
        guard typed.count >= 2 else { return }
        isFinding = true
        defer { isFinding = false }
        let names = labelNames(account)
        let generation = rowsGeneration
        guard let page = await searched(query, in: account, page: nil),
              !Task.isCancelled, generation == rowsGeneration else { return }
        reached(account)
        let found = page.threads.map { MailThread(row: $0, account: account, labelNames: names) }
        let known = Set(found.map(\.id))
        searchResults = (found + local.filter { !known.contains($0.id) }).sorted { $0.date > $1.date }
        searchNextPage = page.nextPage
        isFinding = false
        await askFoundFiles(query, in: account, of: page.threads)
    }

    /// The server's next page of results. Network.
    func findMore(_ typed: String, anywhere: Bool = false) async {
        let query = SearchAnywhere.query(typed.trimmingCharacters(in: .whitespaces), anywhere: anywhere)
        guard let account = searchedAccount, let next = searchNextPage, !isFinding else { return }
        isFinding = true
        defer { isFinding = false }
        let names = labelNames(account)
        let generation = rowsGeneration
        // Another search meanwhile: this page is no longer the one after what is listed.
        guard let page = await searched(query, in: account, page: next), generation == rowsGeneration, searchNextPage == next else { return }
        let known = Set(searchResults.map(\.id))
        searchResults += page.threads.map { MailThread(row: $0, account: account, labelNames: names) }.filter { !known.contains($0.id) }
        searchNextPage = page.nextPage
        isFinding = false
        await askFoundFiles(query, in: account, of: page.threads)
    }
}

/// A search asked for from elsewhere: its words, and an id of its own, so the same search
/// asked for twice runs twice.
nonisolated struct SearchRequest: Equatable, Sendable {
    let query: String
    let id = UUID()
}

/// A search tip shown while the search field is empty: what to type, and what it finds.
nonisolated struct SearchTip: Sendable {
    let words: String
    let meaning: LocalizedStringResource

    /// The Mac finder's tips, in its order. The engine understands each of them for every
    /// account: Gmail's own search, or IMAP search criteria (core 0.1.5).
    static let all: [SearchTip] = [
        SearchTip(words: "from:", meaning: "From someone"),
        SearchTip(words: "cc:", meaning: "Copied to someone"),
        SearchTip(words: "bcc:", meaning: "Sent to someone unseen"),
        SearchTip(words: "has:attachment", meaning: "With attachments"),
        SearchTip(words: "is:unread", meaning: "Unread only"),
        SearchTip(words: "newer_than:7d", meaning: "From the last week"),
    ]

    /// What the field holds once the tip is picked: a word that takes a value ends at its
    /// colon, anything else gets a space to type on.
    var query: String { words + (words.hasSuffix(":") ? "" : " ") }
}
