import Foundation
import NimbraCore

/// People in Search, as on the Mac: the people the accounts write with (and Apple Contacts,
/// when it is on), at most three, for what is typed; picking one searches all the mail
/// exchanged with them (`with:`).
extension AppModel {
    /// The most people Search offers, as on the Mac.
    static let peopleShown: UInt32 = 3

    /// The people to offer for what is typed in Search. None for a search of its own
    /// (`from:`). Disk.
    func findPeople(_ query: String) async {
        guard PersonSearch.offersPeople(for: query) else {
            people = []
            return
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        let limit = Self.peopleShown
        let found = await engine { $0.searchPeople(query: query, limit: limit) } ?? []
        guard !Task.isCancelled else { return }
        people = found
    }

    /// What Search runs for a person picked from People: their mail, from, to or copied to
    /// them, the same on every account. Nil for an address that cannot be searched for.
    /// Memory.
    func searchQuery(for person: FoundPerson) async -> String? {
        let address = person.address
        return await engine(work: { $0.peopleSearchQuery(address: address) }) ?? nil
    }

    /// What a person's picture in People may show: `pass` only when mail from them listed
    /// on this iPhone passed DMARC, as the Mac asks, so a contact never wears a picture
    /// their own mail did not earn.
    func vouched(_ address: String) -> Authenticity {
        let address = address.lowercased()
        let passed = listings.values.contains { listing in
            listing.threads.contains { $0.authenticity == .pass && $0.sender?.email.lowercased() == address }
        }
        return passed ? .pass : .unknown
    }
}
