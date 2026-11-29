import Contacts
import NimbraCore

/// Where Apple Contacts come from: the device's (`DeviceContacts`), the demo's
/// (`SampleContactSource`) or a test's, so nothing but the app itself reads the person's
/// cards.
nonisolated protocol ContactSource: Sendable {
    /// What the person allowed, without asking. Never blocks.
    func status() -> CNAuthorizationStatus
    /// Shows the system's question the first time; later calls give the answer kept. True
    /// for limited access too.
    func requestAccess() async throws -> Bool
    /// Every card with an address, as the engine takes them (`setSystemContacts`), read off
    /// the main actor. `myAddresses` (lowercased) marks the user's own card.
    func cards(myAddresses: Set<String>) async throws -> [SystemContact]
}
