import Foundation
import NimbraCore

/// The sample engine's account contacts: the Gmail account's synced, the other's in the
/// state the demo asks for (`-ContactsState`), and the saved people suggestions and
/// search offer (with the Apple Contacts cards kept). Nothing is fetched; connecting takes any app password, and a sign-in is
/// not possible here.
nonisolated extension SampleEngine {
    func contactsStatus(accountId: String) throws -> ContactsStatus {
        try contactsLock(accountId) { status in status }
    }

    func setContactsEnabled(accountId: String, enabled: Bool) throws -> ContactsStatus {
        try contactsLock(accountId) { status in
            status.enabled = enabled
            status.state = enabled ? .waiting : .off
            if !enabled {
                status.contacts = 0
                status.lastSyncedMs = nil
            }
            return status
        }
    }

    /// Done at once, as if the server answered in no time; a state that waits on the
    /// person stays.
    func syncContacts(accountId: String, force: Bool) throws -> ContactsStatus {
        try contactsLock(accountId) { status in
            switch status.state {
            case .waiting, .synced, .syncing, .failed:
                status.state = .synced
                status.contacts = max(status.contacts, UInt32(SampleData.savedContacts.count))
                status.lastSyncedMs = Int64(Date.now.timeIntervalSince1970 * 1000)
            case .off, .needsPermission, .needsAppPassword, .notAvailable, .rateLimited, .signedOut:
                break
            }
            return status
        }
    }

    func cancelContactsSync(accountId: String) {}

    func beginContactsPermission(accountId: String, redirectUri: String) throws -> SignInRequest {
        throw NimbraError.Failed(message: "The sample mail has no sign-in.")
    }

    func finishContactsPermission(requestId: String, callbackUrl: String) throws -> ContactsStatus {
        throw NimbraError.Failed(message: "The sample mail has no sign-in.")
    }

    /// Any app password is taken: the next sync connects.
    func setCarddavPassword(accountId: String, password: String?) throws -> ContactsStatus {
        try contactsLock(accountId) { status in
            if status.state == .needsAppPassword, !(password ?? "").isEmpty { status.state = .waiting }
            return status
        }
    }

    func searchPeople(query: String, limit: UInt32) -> [FoundPerson] {
        let saved = savedContacts()
        let learnt = [SampleData.mira, SampleData.jonah, SampleData.ana]
            .map { FoundPerson(name: $0.name, address: $0.email, organization: "", saved: false) }
        var seen: Set<String> = []
        return (saved + learnt)
            .filter { seen.insert($0.address.lowercased()).inserted }
            .filter { Self.matches($0.name, $0.address, query: query) || $0.organization.lowercased().hasPrefix(query.lowercased()) }
            .prefix(Int(min(limit, 50)))
            .map(\.self)
    }

    /// The engine's own answer: it needs no account.
    func peopleSearchQuery(address: String) -> String? {
        NimbraCore.peopleSearchQuery(address: address)
    }

    /// The saved people: the Apple Contacts cards kept (but the user's own), then the
    /// accounts' while one of them is synced, once for each address.
    func savedContacts() -> [FoundPerson] {
        let synced = contacts.withLock { $0.values.contains { $0.enabled && $0.contacts > 0 } }
        let cards = systemContacts.withLock { $0 }
            .filter { !$0.isMe }
            .flatMap { card in card.emails.map { FoundPerson(name: card.name, address: $0.address, organization: card.organization, saved: true) } }
        var seen: Set<String> = []
        return (cards + (synced ? SampleData.savedContacts : [])).filter { seen.insert($0.address.lowercased()).inserted }
    }

    /// A word of the name, or the address, starts with what is typed.
    static func matches(_ name: String, _ address: String, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return false }
        return address.lowercased().hasPrefix(query) || name.split(separator: " ").contains { $0.lowercased().hasPrefix(query) }
    }

    private func contactsLock<T: Sendable>(_ accountId: String, _ change: (inout ContactsStatus) -> T) throws -> T {
        try contacts.withLock { statuses in
            guard var status = statuses[accountId] else { throw NimbraError.Invalid(message: "There is no such account here.") }
            let answer = change(&status)
            statuses[accountId] = status
            return answer
        }
    }
}
