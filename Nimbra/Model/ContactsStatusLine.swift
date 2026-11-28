import Foundation

/// The line under an account's address in Settings › Contacts: where its contacts stand,
/// once they are connected.
nonisolated enum ContactsStatusLine: Equatable, Sendable {
    /// Synced: how many contacts are kept.
    case contacts(UInt32)
    /// A sync is running, with how many contacts and changes it has read so far.
    case syncing(done: UInt32)
    /// The last sync failed, in the engine's words.
    case failed(String)
    /// The provider asked to be left alone until then.
    case syncsAgain(Date)
    /// The account's server has no contacts Nimbra can reach.
    case notAvailable
    /// The account's sign-in has ended.
    case notSignedIn
}
