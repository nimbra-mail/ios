import Foundation
import NimbraCore
@testable import Nimbra

/// The filter calls: kept in order for each account, each change recorded.
nonisolated extension FakeEngine {
    func filters(accountId: String) throws -> [MailFilter] {
        try failing("filters")
        return state.withLock { $0.filters[accountId] ?? [] }
    }

    func filterProblem(accountId: String, filter: MailFilter) throws -> FilterProblem? {
        try failing("filterProblem")
        return state.withLock { $0.filterProblem }
    }

    func saveFilter(accountId: String, filter: MailFilter) throws -> MailFilter {
        try record("saveFilter \(accountId) \(filter.id.isEmpty ? "new" : filter.id) \(filter.query)", "saveFilter")
        return state.withLock { state in
            var kept = filter
            if let index = state.filters[accountId]?.firstIndex(where: { $0.id == filter.id }) {
                state.filters[accountId]?[index] = kept
            } else {
                kept.id = "made\(state.calls.count)"
                state.filters[accountId, default: []].append(kept)
            }
            return kept
        }
    }

    func deleteFilter(accountId: String, filterId: String) throws {
        try record("deleteFilter \(accountId) \(filterId)", "deleteFilter")
        state.withLock { $0.filters[accountId]?.removeAll { $0.id == filterId } }
    }

    func moveFilter(accountId: String, filterId: String, to: UInt32) throws {
        try record("moveFilter \(accountId) \(to)", "moveFilter")
        state.withLock { state in
            var list = state.filters[accountId] ?? []
            guard let index = list.firstIndex(where: { $0.id == filterId }) else { return }
            let filter = list.remove(at: index)
            list.insert(filter, at: min(Int(to), list.count))
            state.filters[accountId] = list
        }
    }

    func countFilterMatches(accountId: String, query: String) throws -> UInt32 {
        try record("countFilter \(accountId) \(query)", "countFilterMatches")
        return state.withLock { $0.matching[query] ?? 0 }
    }

    func applyFilter(accountId: String, filter: MailFilter) throws -> UInt32 {
        try record("applyFilter \(accountId) \(filter.id)", "applyFilter")
        return state.withLock { $0.applied }
    }

    func sweepFilters(accountId: String) throws -> UInt32 {
        try record("sweep \(accountId)", "sweepFilters")
        return state.withLock { $0.swept[accountId] ?? 0 }
    }
}
