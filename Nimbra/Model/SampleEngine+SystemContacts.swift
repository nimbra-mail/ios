import Foundation
import NimbraCore

/// The sample engine's Apple Contacts: kept in memory as the engine keeps them, the
/// demo's cards from the start, as if read in an earlier run.
nonisolated extension SampleEngine {
    func setSystemContacts(contacts: [SystemContact]) throws -> UInt32 {
        var seen: Set<String> = []
        let kept = contacts
            .filter { !$0.emails.isEmpty && seen.insert($0.identifier).inserted }
            .prefix(DeviceContacts.mostCards)
        systemContacts.withLock { $0 = Array(kept) }
        return UInt32(kept.count)
    }

    func clearSystemContacts() throws {
        systemContacts.withLock { $0 = [] }
    }

    func systemContactsCount() throws -> UInt32 {
        UInt32(systemContacts.withLock { $0.count })
    }
}
