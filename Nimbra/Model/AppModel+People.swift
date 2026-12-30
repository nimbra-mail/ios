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

    /// The people Search shows before anything is typed: those the mail listed here is from
    /// most, in the accounts searched. The engine says which are people it knows, so no shop
    /// or robot is among them. Disk.
    func familiarPeople(in accounts: [Account.ID], limit: Int = 8) async -> [FoundPerson] {
        var seen = Set<MailThread.ID>()
        var counts: [String: Int] = [:]
        for (key, listing) in listings where key.mailbox != .spam && key.mailbox != .trash {
            for thread in listing.threads where accounts.contains(thread.id.account) && seen.insert(thread.id).inserted {
                guard let address = thread.sender?.email.lowercased(), !address.isEmpty, !isOwnAddress(address) else { continue }
                counts[address, default: 0] += 1
            }
        }
        // A few more than are shown, as some are left out.
        let often = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit * 3).map(\.key)
        guard !often.isEmpty else { return [] }
        return await engine { engine in
            often.lazy
                .compactMap { address in
                    engine.searchPeople(query: address, limit: 3).first { $0.address.lowercased() == address }
                }
                .prefix(limit)
                .map(\.self)
        } ?? []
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
