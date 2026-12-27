import Foundation
import NimbraCore

/// The demo's mail one message a row (Group messages into conversations, off): each message of
/// the sample conversations with an id of its own, and what was done to it alone.
nonisolated struct SampleMessages: Sendable {
    struct Change: Sendable {
        var unread: Bool?
        var starred: Bool?
        var movedTo: Mailbox?
        var labels: [String]?
        var isDeleted = false
    }

    var changes: [String: Change] = [:]
}

nonisolated extension SampleEngine {
    /// One message's row, and its message.
    private struct One {
        var row: NimbraCore.ThreadRow
        let message: MailMessage
    }

    /// Every message of `rows`' conversations, as they are now, newest first.
    private func messages(of rows: [NimbraCore.ThreadRow], in account: String) throws -> [One] {
        let changes = messageRows.withLock { $0.changes }
        let ones = try rows.flatMap { conversation -> [One] in
            let messages = try readThread(accountId: account, threadId: conversation.id).messages
            return messages.enumerated().compactMap { index, message in
                let id = "m:\(conversation.id):\(index)"
                let change = changes[id]
                guard change?.isDeleted != true else { return nil }
                // A conversation is unread, and starred, for its latest message.
                let isLatest = index == messages.count - 1
                var row = conversation
                row.id = id
                row.sender = message.sender
                row.senderAddress = message.address
                row.snippet = message.snippet
                row.timestampMs = message.timestampMs
                row.unread = change?.unread ?? (conversation.unread && isLatest)
                row.starred = change?.starred ?? (conversation.starred && isLatest)
                row.labels = change?.labels ?? conversation.labels
                row.messageCount = 1
                row.hasAttachments = !message.attachments.isEmpty
                row.senders = [message.from]
                row.recipients = message.to
                return One(row: row, message: message)
            }
        }
        return ones.sorted { $0.row.timestampMs > $1.row.timestampMs }
    }

    private func one(_ id: String, in account: String) throws -> One {
        guard let one = try messages(of: cachedThreads(accountId: account, mailbox: .allMail), in: account).first(where: { $0.row.id == id }) else {
            throw NimbraError.NotFound
        }
        return one
    }

    /// The conversation a row is of: its own id, or a message's (this engine made that id).
    func conversation(of id: String) -> String {
        guard isMessageRow(id), let end = id.lastIndex(of: ":") else { return id }
        return String(id.dropFirst(2)[..<end])
    }

    func messagesPage(accountId: String, mailbox: Mailbox, page: String?, limit: UInt32) throws -> ThreadPage {
        if offline { throw NimbraError.Offline }
        let changes = messageRows.withLock { $0.changes }
        let here = try messages(of: cachedThreads(accountId: accountId, mailbox: mailbox), in: accountId).filter { one in
            let moved = changes[one.row.id]?.movedTo
            return moved == nil || moved == mailbox || mailbox == .allMail
        }
        let listed = Set(here.map(\.row.id))
        let moved = try messages(of: cachedThreads(accountId: accountId, mailbox: .allMail), in: accountId).filter { one in
            changes[one.row.id]?.movedTo == mailbox && !listed.contains(one.row.id)
        }
        return ThreadPage(threads: (here + moved).map(\.row).sorted { $0.timestampMs > $1.timestampMs }, nextPage: nil)
    }

    func readMessage(accountId: String, rowId: String) throws -> NimbraCore.MailThread {
        if offline { throw NimbraError.Offline }
        return NimbraCore.MailThread(id: rowId, messages: [try one(rowId, in: accountId).message])
    }

    func searchMessages(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        if offline { throw NimbraError.Offline }
        let found = try search(accountId: accountId, query: query, page: page, limit: limit)
        // In a conversation found by who wrote, the messages of theirs.
        let senders = FilterMatch(query: query).lines.filter { $0.kind == .from }.map(\.values)
        let rows = try messages(of: found.threads, in: accountId).map(\.row).filter { row in
            senders.allSatisfy { $0.contains { "\(row.sender) \(row.senderAddress ?? "")".localizedStandardContains($0) } }
        }
        return ThreadPage(threads: rows, nextPage: nil)
    }

    /// The sample rows already say.
    func searchAttachmentFacts(accountId: String, query: String, threadIds: [String], newestMs: Int64) throws -> [AttachmentFacts] {
        threadIds.map { _ in AttachmentFacts(files: nil, invite: nil) }
    }

    /// What was done to one message alone.
    func applyToMessage(_ id: String, in account: String, action: ThreadAction) throws {
        _ = try one(id, in: account)
        messageRows.withLock { kept in
            var change = kept.changes[id] ?? SampleMessages.Change()
            switch action {
            case .markRead: change.unread = false
            case .markUnread: change.unread = true
            case .star: change.starred = true
            case .unstar: change.starred = false
            case .done: change.movedTo = .done
            case .trash: change.movedTo = .trash
            case .spam: change.movedTo = .spam
            case .moveToInbox, .untrash, .notSpam: change.movedTo = .inbox
            }
            kept.changes[id] = change
        }
    }

    func relabelMessage(_ id: String, in account: String, add: [String], remove: [String], movedTo: Mailbox? = nil) throws {
        let labels = try one(id, in: account).row.labels
        messageRows.withLock { kept in
            var change = kept.changes[id] ?? SampleMessages.Change()
            change.labels = labels.filter { !remove.contains($0) && !add.contains($0) } + add
            if let movedTo { change.movedTo = movedTo }
            kept.changes[id] = change
        }
    }

    func deleteMessage(_ id: String, in account: String) throws {
        _ = try one(id, in: account)
        messageRows.withLock { $0.changes[id, default: SampleMessages.Change()].isDeleted = true }
    }
}
