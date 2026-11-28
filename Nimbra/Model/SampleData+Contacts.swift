import Foundation
import NimbraCore

/// The demo accounts' own contacts: a few saved people, two with a photo, so suggestions,
/// People in Search and Settings › Contacts show them. Never anyone's real contacts.
nonisolated extension SampleData {
    /// Saved in the work account's Google Contacts.
    static let savedContacts: [FoundPerson] = [
        FoundPerson(name: elena.name, address: elena.email, organization: "Northwind Studio", saved: true),
        FoundPerson(name: jordan.name, address: jordan.email, organization: "Pike", saved: true),
        FoundPerson(name: "Joana Silva", address: joana.email, organization: "Riangle", saved: true),
    ]

    /// The photos saved with them (the Account contacts source), by address.
    static let contactPhotos: [String: SamplePicture] = [
        elena.email: SamplePicture(color: 0xD9467A, mark: .person),
        jordan.email: SamplePicture(color: 0x2563EB, mark: .person),
    ]

    /// Each demo account's contacts as the engine would have them: the Gmail account's
    /// synced, the other's in `other` (by default, waiting for an app password).
    static func contactsStatuses(other: ContactsState?) -> [String: ContactsStatus] {
        let synced = Int64(Date.now.addingTimeInterval(-6 * 60).timeIntervalSince1970 * 1000)
        let state = other ?? .needsAppPassword
        return [
            work.id: ContactsStatus(
                accountId: work.id, enabled: true, provider: .google, state: .synced,
                contacts: UInt32(savedContacts.count), lastSyncedMs: synced
            ),
            personal.id: ContactsStatus(
                accountId: personal.id, enabled: state != .off, provider: .cardDav, state: state,
                contacts: state == .synced ? 128 : 0, lastSyncedMs: state == .synced ? synced : nil
            ),
        ]
    }

    #if DEBUG
    /// The other account's state for a screenshot: `-ContactsState off|waiting|synced|
    /// syncing|needs-permission|needs-app-password|not-available|failed|rate-limited|signed-out`.
    static func contactsState(named name: String?) -> ContactsState? {
        let inAnHour = Int64(Date.now.addingTimeInterval(60 * 60).timeIntervalSince1970 * 1000)
        return switch name {
        case "off": .off
        case "waiting": .waiting
        case "synced": .synced
        case "syncing": .syncing(done: 48)
        case "needs-permission": .needsPermission
        case "needs-app-password": .needsAppPassword
        case "not-available": .notAvailable
        case "failed": .failed(message: "The contacts server didn’t answer. Try again later.", retryAtMs: inAnHour)
        case "rate-limited": .rateLimited(untilMs: inAnHour)
        case "signed-out": .signedOut
        default: nil
        }
    }
    #endif
}
