import NimbraCore

/// The sample engine's starred senders, kept in memory. No new sample mail comes, so
/// nothing is starred by itself.
extension SampleEngine {
    func starredSenders() -> [StarredSenderEntry] { settings.withLock { $0.starredSenders } }

    func starSender(address: String) throws -> Bool {
        settings.withLock { settings in
            guard !settings.starredSenders.contains(where: { $0.address == address }) else { return false }
            settings.starredSenders.append(StarredSenderEntry(address: address, sinceMs: 0))
            return true
        }
    }

    func unstarSender(address: String) throws -> StarredSenderEntry? {
        settings.withLock { settings in
            guard let index = settings.starredSenders.firstIndex(where: { $0.address == address }) else { return nil }
            return settings.starredSenders.remove(at: index)
        }
    }

    func restoreStarredSender(sender: StarredSenderEntry) throws {
        settings.withLock { $0.starredSenders.append(sender) }
    }
}
