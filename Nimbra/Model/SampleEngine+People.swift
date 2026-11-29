import Foundation
import NimbraCore

/// The sample engine's People in Search: the people the sample mail writes with, found by
/// a word of their name, their address or their company.
nonisolated extension SampleEngine {
    /// Apple Contacts first, while they are handed over, then the people the mail writes
    /// with; each address once, never the user's own.
    func searchPeople(query: String, limit: UInt32) -> [FoundPerson] {
        let cards = systemContacts.withLock { $0 }
            .filter { !$0.isMe }
            .flatMap { card in card.emails.map { FoundPerson(name: card.name, address: $0.address, organization: card.organization, saved: true) } }
        let learnt = [SampleData.mira, SampleData.jonah, SampleData.ana, SampleData.elena]
            .map { FoundPerson(name: $0.name, address: $0.email, organization: "", saved: false) }
        var seen: Set<String> = []
        return (cards + learnt)
            .filter { Self.matches($0.name, $0.address, query: query) && seen.insert($0.address.lowercased()).inserted }
            .prefix(Int(min(limit, 50)))
            .map(\.self)
    }

    /// The engine's own answer: it needs no account.
    func peopleSearchQuery(address: String) -> String? {
        NimbraCore.peopleSearchQuery(address: address)
    }

    /// A word of the name, or the address, starts with what is typed.
    static func matches(_ name: String, _ address: String, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return false }
        return address.lowercased().hasPrefix(query) || name.split(separator: " ").contains { $0.lowercased().hasPrefix(query) }
    }
}
