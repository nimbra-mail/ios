import Foundation

/// The recent searches Search offers while its field is empty, kept on this device only.
extension AppModel {
    /// The most kept.
    static let recentSearchesKept = 5

    /// Reads them as Search opens. Disk.
    func loadRecentSearches() {
        recentSearches = recentSearchStore.load()
    }

    /// Keeps a search someone went through with (Return, or a result opened), first in the
    /// list. Disk.
    func keepSearch(_ search: RecentSearch) {
        guard !search.isEmpty else { return }
        var search = search
        search.accounts = searchedAccounts
        let others = recentSearches.filter { !$0.isSame(as: search) }
        setRecentSearches(Array(([search] + others).prefix(Self.recentSearchesKept)))
    }

    /// Those made where Search looks now: another Space's stay its own, and are never sent to
    /// this one's provider.
    var shownRecentSearches: [RecentSearch] {
        let here = Set(searchedAccounts)
        return recentSearches.filter { !here.isDisjoint(with: $0.accounts) }
    }

    func forgetSearch(_ search: RecentSearch) {
        setRecentSearches(recentSearches.filter { $0 != search })
    }

    /// Clear, and whenever mail kept on this device goes: they name the people in it. Disk.
    func forgetRecentSearches() {
        setRecentSearches([])
    }

    private func setRecentSearches(_ searches: [RecentSearch]) {
        recentSearches = searches
        recentSearchStore.save(searches)
    }
}
