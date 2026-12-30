import Foundation

/// The conversations with `sender` (an address) that share a row, newest first.
nonisolated struct SenderThreads: Equatable, Sendable {
    let sender: String
    var threads: [MailThread]
}

/// An open group: the list it is in, and whose it is.
nonisolated struct SenderGroupRef: Hashable, Sendable {
    let key: ListingKey
    let sender: String
}

/// A row of a list: a conversation, or a group of them.
nonisolated enum ListEntry: Equatable, Identifiable, Sendable {
    case thread(MailThread)
    case group(sender: String, threads: [MailThread])

    /// The conversation the row stands at: a group's newest.
    var thread: MailThread {
        switch self {
        case .thread(let thread): thread
        case .group(_, let threads): threads[0]
        }
    }

    var id: MailThread.ID { thread.id }

    /// All the row stands for: two or more in a group.
    var threads: [MailThread] {
        switch self {
        case .thread(let thread): [thread]
        case .group(_, let threads): threads
        }
    }
}

/// `loaded` (newest first) with each group's conversations in one row, where its newest
/// stands. While more is to come (`hasMore`), a group older than the list reaches waits.
nonisolated func listEntries(loaded: [MailThread], groups: [SenderThreads], hasMore: Bool) -> [ListEntry] {
    let byID = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let oldest = loaded.map(\.date).min()
    var grouped: Set<MailThread.ID> = []
    var rows: [ListEntry] = []
    for group in groups where group.threads.count >= 2 {
        // The loaded copy is the one brought up to date.
        let threads = group.threads.map { byID[$0.id] ?? $0 }.sorted { $0.date > $1.date }
        if hasMore, byID[threads[0].id] == nil, let oldest, threads[0].date < oldest { continue }
        grouped.formUnion(threads.map(\.id))
        rows.append(.group(sender: group.sender, threads: threads))
    }
    let atLoaded = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var entries: [ListEntry] = loaded.compactMap { thread in
        atLoaded[thread.id] ?? (grouped.contains(thread.id) ? nil : .thread(thread))
    }
    // A group whose newest is not listed goes in by its date.
    for row in rows where byID[row.id] == nil {
        let at = entries.firstIndex { $0.thread.date < row.thread.date } ?? entries.endIndex
        entries.insert(row, at: at)
    }
    return entries
}
