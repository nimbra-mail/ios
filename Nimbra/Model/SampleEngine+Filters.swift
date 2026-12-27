import Foundation
import NimbraCore

/// The sample accounts' filters, kept for the run and counted from the sample mail.
nonisolated extension SampleEngine {
    func filters(accountId: String) throws -> [MailFilter] {
        filterBook.withLock { $0[accountId] ?? [] }
    }

    /// As the engine answers, in its order.
    func filterProblem(accountId: String, filter: MailFilter) throws -> FilterProblem? {
        let query = filter.query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, query.utf8.count <= FilterMatch.longest else { return .notASearch }
        let lines = FilterMatch(query: query).lines
        let words = lines.filter { $0.kind == .words }.flatMap(\.values)
        if words.contains(where: { word in Self.gmailWords.contains { word.lowercased().contains($0) } }) { return .onlyGmailKnows }
        // Only what leaves mail out, a place or a date catches everything else.
        let narrows = lines.contains { line in
            line.kind != .without && !(line.kind == .words && line.values.contains { word in
                word.hasPrefix("-") || Self.wideWords.contains { word.lowercased().hasPrefix($0) }
            })
        }
        if !narrows { return .matchesEverything }
        if !filter.archive, !filter.markRead, !filter.star, !filter.trash, filter.labelIds.isEmpty, filter.moveTo == nil { return .noAction }
        let kept = try filters(accountId: accountId)
        return kept.count >= 200 && !kept.contains { $0.id == filter.id } ? .tooMany : nil
    }

    private static let gmailWords = [
        "category:", "larger:", "smaller:", "size:", "deliveredto:", "list:", "rfc822msgid:", "around:", "is:important",
    ]
    private static let wideWords = ["in:", "is:", "before:", "after:", "since:", "older", "newer"]

    func saveFilter(accountId: String, filter: MailFilter) throws -> MailFilter {
        if let problem = try filterProblem(accountId: accountId, filter: filter) { throw NimbraError.Invalid(message: "\(problem)") }
        return filterBook.withLock { book in
            var kept = filter
            if let index = book[accountId]?.firstIndex(where: { $0.id == filter.id }) {
                book[accountId]?[index] = kept
            } else {
                kept.id = UUID().uuidString
                book[accountId, default: []].append(kept)
            }
            return kept
        }
    }

    func deleteFilter(accountId: String, filterId: String) throws {
        filterBook.withLock { $0[accountId]?.removeAll { $0.id == filterId } }
    }

    func moveFilter(accountId: String, filterId: String, to: UInt32) throws {
        filterBook.withLock { book in
            var list = book[accountId] ?? []
            guard let index = list.firstIndex(where: { $0.id == filterId }) else { return }
            let filter = list.remove(at: index)
            list.insert(filter, at: min(Int(to), list.count))
            book[accountId] = list
        }
    }

    func countFilterMatches(accountId: String, query: String) throws -> UInt32 {
        UInt32(min(try caught(accountId, query).count, FilterForm.mostCounted))
    }

    func applyFilter(accountId: String, filter: MailFilter) throws -> UInt32 {
        let caught = try caught(accountId, filter.query)
        for id in Set(caught.map { conversation(of: $0.id) }) {
            let labels = filter.labelIds + [filter.moveTo].compactMap(\.self)
            if !labels.isEmpty { try relabel(accountId: accountId, threadId: id, add: labels, remove: []) }
            if filter.star { _ = try apply(accountId: accountId, threadId: id, action: .star) }
            if filter.markRead { _ = try apply(accountId: accountId, threadId: id, action: .markRead) }
            if filter.trash {
                _ = try apply(accountId: accountId, threadId: id, action: .trash)
            } else if filter.archive || filter.moveTo != nil {
                _ = try apply(accountId: accountId, threadId: id, action: .done)
            }
        }
        return UInt32(caught.count)
    }

    /// No sample mail arrives while the app is closed.
    func sweepFilters(accountId: String) throws -> UInt32 { 0 }

    /// The messages a search catches, without the user's own.
    private func caught(_ accountId: String, _ query: String) throws -> [NimbraCore.ThreadRow] {
        let own = Set(accounts().first { $0.id == accountId }.map { [$0.email.lowercased()] + $0.aliases.map { $0.address.lowercased() } } ?? [])
        return try searchMessages(accountId: accountId, query: query, page: nil, limit: 500).threads
            .filter { !own.contains($0.senderAddress?.lowercased() ?? "") }
    }

    /// What a sample search looks at in a conversation.
    struct Searched {
        /// Names and addresses, in one text each.
        var from: [String]
        var to: [String]
        /// Everyone's address, the user's too.
        var everyone: Set<String>
        var subject: String
        var text: String
        var hasFiles: Bool
        var isUnread: Bool
        var isStarred: Bool
    }

    /// Whether a conversation matches a search, read as the engine reads it: every line, with
    /// one of its values.
    static func matches(_ search: FilterMatch, _ mail: Searched) -> Bool {
        search.lines.allSatisfy { line in
            switch line.kind {
            case .from: line.values.contains { value in mail.from.contains { $0.localizedStandardContains(value) } }
            case .to: line.values.contains { value in mail.to.contains { $0.localizedStandardContains(value) } }
            case .subject: line.values.contains { mail.subject.localizedStandardContains($0) }
            case .words: line.values.contains { matches($0, mail) }
            case .without: !line.values.contains { mail.text.localizedStandardContains($0) }
            case .attachment: mail.hasFiles
            }
        }
    }

    /// A value of Has the words: `is:unread` and the like, or a word anywhere.
    private static func matches(_ word: String, _ mail: Searched) -> Bool {
        if word.hasPrefix("-") { return !matches(String(word.dropFirst()), mail) }
        let parts = word.split(separator: ":", maxSplits: 1).map { $0.lowercased().replacing("\"", with: "") }
        guard !word.hasPrefix("\""), parts.count == 2 else { return mail.text.localizedStandardContains(word.replacing("\"", with: "")) }
        return switch (parts[0], parts[1]) {
        case ("with", let who): mail.everyone.contains(who)
        case ("from", let who): mail.from.contains { $0.localizedStandardContains(who) }
        case ("to", let who): mail.to.contains { $0.localizedStandardContains(who) }
        case ("subject", let words): mail.subject.localizedStandardContains(words)
        case ("is", "unread"): mail.isUnread
        case ("is", "read"): !mail.isUnread
        case ("is", "starred"): mail.isStarred
        case ("in", "anywhere"), ("before", _), ("after", _), ("since", _), ("older_than", _), ("newer_than", _), ("older", _), ("newer", _): true
        default: mail.text.localizedStandardContains(word)
        }
    }
}

nonisolated extension SampleData {
    /// The sample accounts' filters, in the order they run.
    static let filters: [Account.ID: [MailFilter]] = [
        work.id: [
            MailFilter(id: "sample-filter-linear", query: "from:\(linear.email)", archive: true, markRead: true),
            MailFilter(id: "sample-filter-invoices", query: "subject:invoice has:attachment", star: true, labelIds: [SampleEngine.labelID("Finance")]),
        ],
        personal.id: [
            MailFilter(id: "sample-filter-trips", query: "from:flytap.com", moveTo: SampleEngine.labelID("Travel")),
        ],
    ]
}
