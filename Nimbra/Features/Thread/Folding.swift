/// How a thread's messages show under its subject: oldest first and the latest last, as the
/// Mac shows a conversation (or newest first, as Settings › Appearance may say); each folded
/// to a line or open. The latest is open until it is folded, and a conversation opens on
/// what is new: its unread messages open too (desktop 0.1.48, core's `Message::unread`).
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

    /// The earlier messages a conversation opens with: the unread ones, as they were when
    /// it opened (they stay open as they are read). The latest is open by itself.
    static func opening(_ messages: [Message]) -> Set<Message.ID> {
        guard folds(messages) else { return [] }
        return Set(messages.dropLast().filter(\.unread).map(\.id))
    }

    /// Whether its messages fold: a conversation of two or more.
    static func folds(_ messages: [Message]) -> Bool {
        messages.count > 1
    }
}

// MARK: A long conversation's middle

nonisolated extension Folding {
    /// The messages (by place in `messages`, oldest first) a conversation of five or more
    /// hides behind one line ("3 hidden messages"), as the Mac does: all but the oldest, the
    /// latest and the one before it, until they are shown (`revealed`). Those from the
    /// oldest open one on (`open`: opened by hand, or open as they came) show. Empty when
    /// fewer than two would hide.
    static func hidden(_ messages: [Message], open: Set<Message.ID>, revealed: Bool) -> Range<Int> {
        // The one before the latest and the latest show.
        let end = max(messages.count - 2, 1)
        let start = 1
        let firstOpen = (start..<end).first { open.contains(messages[$0].id) } ?? end
        guard !revealed, firstOpen - start >= 2 else { return 0..<0 }
        return start..<firstOpen
    }

    /// Who sent the hidden messages, each once, oldest first: the line's faces and names.
    static func senders(_ hidden: ArraySlice<Message>) -> [Person] {
        var people: [Person] = []
        for message in hidden where !people.contains(where: { $0.email.lowercased() == message.from.email.lowercased() }) {
            people.append(message.from)
        }
        return people
    }

    /// "Mira", "Mira and Jonah", "Mira, Jonah and Ada", "Mira, Jonah and 2 others": the
    /// senders by first name, as the Mac words them.
    static func names(_ senders: [Person]) -> String {
        // An address alone shows its part before the @.
        let first = senders.prefix(3).map { String($0.firstName.split(separator: "@").first ?? "") }
        switch (first.count, senders.count) {
        case (0, _): return ""
        case (1, _): return first[0]
        case (2, _): return String(localized: "\(first[0]) and \(first[1])")
        case (_, 3): return String(localized: "\(first[0]), \(first[1]) and \(first[2])")
        default: return String(localized: "\(first[0]), \(first[1]) and \(senders.count - 2) others")
        }
    }
}
