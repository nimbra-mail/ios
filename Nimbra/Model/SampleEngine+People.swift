import Foundation
import NimbraCore

/// The sample engine's People in Search: the people the sample mail writes with, found by
/// a word of their name, their address or their company.
nonisolated extension SampleEngine {
    func searchPeople(query: String, limit: UInt32) -> [FoundPerson] {
        [SampleData.mira, SampleData.jonah, SampleData.ana, SampleData.elena]
            .map { FoundPerson(name: $0.name, address: $0.email, organization: "", saved: false) }
            .filter { Self.matches($0.name, $0.address, query: query) }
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
