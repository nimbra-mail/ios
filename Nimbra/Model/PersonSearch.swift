import Foundation

/// The search a person picked from the People suggestions runs, in the search words the
/// account's server understands: Gmail's own search takes mail from or to them; an
/// IMAP search takes every word together, so any other account searches mail from them.
nonisolated enum PersonSearch {
    static func query(for address: String, kind: Account.Kind) -> String {
        let address = address.trimmingCharacters(in: .whitespaces)
        return switch kind {
        case .gmail: "from:\(address) OR to:\(address)"
        case .microsoft, .imap: "from:\(address)"
        }
    }

    /// What is typed is a search of its own (`from:`, `is:unread`): no people for it.
    static func offersPeople(for query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return !query.isEmpty && !query.contains(":")
    }
}
