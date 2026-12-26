import Foundation

/// The Scheduled list Mailboxes opens: an account's, or every account's of the Space.
nonisolated struct ScheduledList: Hashable, Sendable {
    /// Nil: every account.
    var account: Account.ID?

    static let every = ScheduledList(account: nil)
}
