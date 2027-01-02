import NimbraCore
@testable import Nimbra

/// The starred senders, kept as the engine keeps them.
extension FakeEngine {
    func starredSenders() -> [StarredSenderEntry] { state.withLock { $0.starredSenders } }

    func starSender(address: String) throws -> Bool {
        try record("starSender \(address)", "starSender")
        guard isEmailAddress(text: address) else { throw NimbraError.Invalid(message: "That is not an email address.") }
        return state.withLock { state in
            guard !state.starredSenders.contains(where: { $0.address == address }) else { return false }
            state.starredSenders.append(StarredSenderEntry(address: address, sinceMs: state.now))
            return true
        }
    }

    func unstarSender(address: String) throws -> StarredSenderEntry? {
        try record("unstarSender \(address)", "unstarSender")
        return state.withLock { state in
            guard let index = state.starredSenders.firstIndex(where: { $0.address == address }) else { return nil }
            return state.starredSenders.remove(at: index)
        }
    }

    func restoreStarredSender(sender: StarredSenderEntry) throws {
        try record("restoreStarredSender \(sender.address)", "restoreStarredSender")
        state.withLock { $0.starredSenders.append(sender) }
    }
}
