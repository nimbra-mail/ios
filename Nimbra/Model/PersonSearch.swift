import Foundation

/// When Search offers People. Picking one runs the engine's `with:` search
/// (`AppModel.searchQuery(for:)`).
nonisolated enum PersonSearch {
    /// What is typed is a search of its own (`from:`, `is:unread`): no people for it.
    static func offersPeople(for query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return !query.isEmpty && !query.contains(":")
    }
}
