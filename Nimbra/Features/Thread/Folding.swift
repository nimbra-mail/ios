/// How a thread's messages show under its subject: oldest first and the latest last, as the
/// Mac shows a conversation (or newest first, as Settings › Appearance may say); each folded
/// to a line or open. The latest is open until it is folded.
nonisolated enum Folding {
    /// The messages (oldest first, as a thread keeps them) in the order shown.
    static func ordered(_ messages: [Message], newestFirst: Bool) -> [Message] {
        newestFirst ? messages.reversed() : messages
    }

    /// The messages shown open: the ones opened by hand, and the latest unless it was folded.
    /// A message alone is always open: only a conversation folds.
    static func open(_ messages: [Message], expanded: Set<Message.ID>, latestFolded: Bool) -> Set<Message.ID> {
        guard let latest = messages.last, !latestFolded || !folds(messages) else { return expanded }
        return expanded.union([latest.id])
    }

    /// Whether its messages fold: a conversation of two or more.
    static func folds(_ messages: [Message]) -> Bool {
        messages.count > 1
    }
}
