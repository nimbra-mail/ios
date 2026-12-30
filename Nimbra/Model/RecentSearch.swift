import Foundation

/// A search made before, offered again while the field is empty.
nonisolated struct RecentSearch: Codable, Equatable, Sendable {
    var words: String
    var filters: SearchFilters
    /// Where it was made: it is offered, and asked, only where one of them is searched.
    var accounts: [Account.ID]

    init(words: String, filters: SearchFilters = SearchFilters(), accounts: [Account.ID] = []) {
        self.accounts = accounts
        self.words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        self.filters = filters
    }

    var isEmpty: Bool { words.isEmpty && filters.isEmpty }

    /// What tells it from the others offered, whose titles may be the same.
    var key: [String] { [title, filters.who?.query ?? ""] + accounts }

    /// The same search in the same place, whatever the case of its words.
    func isSame(as other: RecentSearch) -> Bool {
        filters == other.filters && (accounts == other.accounts || !Set(accounts).isDisjoint(with: other.accounts)) && words.localizedCaseInsensitiveCompare(other.words) == .orderedSame
    }

    /// As one line: "invoice, From Ana, Has file".
    var title: String {
        var parts = words.isEmpty ? [] : [words]
        if let who = filters.who { parts.append(who.title) }
        if let age = filters.age { parts.append(String(localized: age.title)) }
        if filters.hasFile { parts.append(String(localized: "Has file")) }
        if filters.isUnread { parts.append(String(localized: "Unread")) }
        if filters.anywhere { parts.append(String(localized: "Trash and Spam")) }
        return parts.joined(separator: ", ")
    }
}

nonisolated extension SearchFilters.Who {
    /// "From Ana", or the name alone for the mail in both directions.
    var title: String { isAnyDirection ? shown : String(localized: "From \(shown)") }
}
