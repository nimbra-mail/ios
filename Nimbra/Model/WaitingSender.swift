import Foundation

/// Someone who waits for an answer in Gatekeeper, in the account they wrote to.
nonisolated struct WaitingSender: Hashable, Sendable {
    let account: Account.ID
    /// Lowercased: a sender is one person however their address is written.
    let address: String

    /// Who wrote the thread; nil when its row names no address.
    init?(_ thread: MailThread) {
        guard let address = thread.sender?.email, !address.isEmpty else { return nil }
        account = thread.id.account
        self.address = address.lowercased()
    }
}

extension Person {
    /// The name as shown, or the address when the mail gave no name.
    nonisolated var nameOrAddress: String { name.isEmpty ? email : name }
}
