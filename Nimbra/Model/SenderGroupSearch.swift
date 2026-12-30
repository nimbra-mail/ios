import Foundation

/// An open group's search for its sender's older mail: what it found and where it stands.
nonisolated struct SenderGroupSearch: Sendable {
    /// An account still to ask, and for which page; nil asks for the first.
    nonisolated struct Page: Sendable {
        let account: Account.ID
        var next: String?
    }

    /// A late answer to a search with another token changes nothing.
    var token = UUID()
    var found: [MailThread] = []
    var ask: [Page] = []
    var unreadOnly = false
    var isLoading = false
    var isOffline = false
    /// Accounts not asked again until the list is scrolled: an empty page, or a failure.
    var resting: Set<Account.ID> = []
    /// Grows when there is a next page to ask for right away.
    var step = 0
    /// Rate limits in a row, for the growing pause.
    var limited = 0
    /// Conversations left, so the server's pages moved: start from the first again.
    var restarts = false

    var next: Page? { isOffline ? nil : ask.first { !resting.contains($0.account) } }
}
