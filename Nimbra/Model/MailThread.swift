import Foundation
import NimbraCore

/// A conversation: what a row in a mailbox stands for. Listings carry its summary; its
/// messages come once it is read (`AppModel.loadMessages`).
nonisolated struct MailThread: Identifiable, Hashable, Sendable {
    /// A thread's id is its account's own: the account tells two apart.
    nonisolated struct ID: Hashable, Sendable {
        let account: Account.ID
        let thread: String
    }

    let id: ID
    var subject: String
    /// Who the row names: the latest message's sender.
    var sender: Person?
    var snippet: String
    var date: Date
    var messageCount: Int
    /// Its labels' names (the account's own labels; not Inbox, Starred and the like).
    var labels: [String]
    var isUnread: Bool
    var isStarred: Bool
    /// Whether the receiving server vouched for the sender, for their picture.
    var authenticity: Authenticity
    /// Set while snoozed: the thread is out of the inbox until then.
    var snoozedUntil: Date?
    /// Whether any of its messages has files attached, for the row's paperclip. Nil while
    /// not known: Gmail's rows do not say until asked (`AppModel+AttachmentFlags`).
    var hasAttachments: Bool?
    /// The latest message it shows was written but never sent: "Draft" on its row, outside Drafts.
    var isDraft = false
    /// Who a row can name (`RowPeople`): who wrote in it, newest first, and who the latest
    /// message the account sent went to, for Sent and Drafts. Empty for a row kept before
    /// the engine said.
    var senders: [Person] = []
    var recipients: [Person] = []
    /// Whom the account's own messages here went to, as the engine groups by.
    var writtenTo: [String] = []
    /// Its messages, oldest first, once read. Empty in a listing.
    var messages: [Message]
    /// The messages it sets aside where it is open, oldest first: in Trash or Spam
    /// when it is open elsewhere, and the others when it is open in Trash or Spam
    /// ("1 deleted message", shown on asking).
    var aside: [Message] = []
    /// The mailbox it is in, from its row's labels (`Mailbox.found`), for a search result's
    /// pill. Nil when the row did not say.
    var place: Mailbox?

    init(
        id: ID, subject: String, sender: Person?, snippet: String, date: Date, messageCount: Int,
        labels: [String] = [], isUnread: Bool = false, isStarred: Bool = false,
        authenticity: Authenticity = .unknown, snoozedUntil: Date? = nil, hasAttachments: Bool? = nil,
        messages: [Message] = []
    ) {
        self.id = id
        self.subject = subject
        self.sender = sender
        self.snippet = snippet
        self.date = date
        self.messageCount = messageCount
        self.labels = labels
        self.isUnread = isUnread
        self.isStarred = isStarred
        self.authenticity = authenticity
        self.snoozedUntil = snoozedUntil
        self.hasAttachments = hasAttachments
        self.messages = messages
    }

    /// A thread from its messages (sample mail): the row's summary comes from the latest.
    init(id: ID, subject: String, messages: [Message], labels: [String] = [], isUnread: Bool = false, isStarred: Bool = false) {
        let latest = messages.last
        self.init(
            id: id, subject: subject, sender: latest?.from, snippet: latest?.summary ?? "",
            date: latest?.date ?? .distantPast, messageCount: messages.count, labels: labels,
            isUnread: isUnread, isStarred: isStarred, authenticity: latest?.authenticity ?? .unknown,
            hasAttachments: messages.contains { !$0.attachments.isEmpty }, messages: messages
        )
    }

    /// An engine row in `account`. `labelNames` names the account's labels by id; the
    /// labels it does not name (Inbox, the categories) are left out.
    init(row: NimbraCore.ThreadRow, account: Account.ID, labelNames: [String: String] = [:]) {
        self.init(
            id: ID(account: row.accountId ?? account, thread: row.id),
            subject: row.subject,
            sender: Person(name: row.sender, email: row.senderAddress ?? ""),
            snippet: row.snippet,
            date: Date(milliseconds: row.timestampMs),
            messageCount: Int(row.messageCount),
            labels: row.labels.compactMap { labelNames[$0] },
            isUnread: row.unread,
            isStarred: row.starred,
            authenticity: row.authenticity,
            hasAttachments: row.hasAttachments
        )
        place = Mailbox.found(labels: row.labels)
        isDraft = row.draft
        senders = row.senders.map(Person.init)
        recipients = row.recipients.map(Person.init)
        writtenTo = row.writtenTo
    }

    var latest: Message? { messages.last }

    /// The thread with the messages it sets aside shown among the others.
    var withAside: MailThread {
        var thread = self
        thread.messages = (messages + aside).sorted { $0.date < $1.date }
        thread.aside = []
        return thread
    }

    /// Lays out `all` (oldest first) for where the thread is open: Trash or Spam (`bin`)
    /// shows only its messages there, anywhere else (nil) sets those aside. When none would
    /// show (messages kept before they said where they are), all do.
    mutating func arrange(_ all: [Message], in bin: MessageBin?) {
        let shown = all.filter { $0.bin == bin }
        messages = shown.isEmpty ? all : shown
        aside = shown.isEmpty ? [] : all.filter { $0.bin != bin }
    }

    /// Whether `person`'s latest message here was vouched for: what their picture may be.
    /// Someone it was only sent to is `unknown`.
    func senderAuthenticity(of person: Person) -> Authenticity {
        guard !messages.isEmpty else { return person.email == sender?.email ? authenticity : .unknown }
        let address = person.email.lowercased()
        return messages.last { $0.from.email.lowercased() == address }?.authenticity ?? .unknown
    }

    /// Whether `person` wrote one of the account's own copies here (the user's replies),
    /// which show their picture with no check.
    func wroteOwnCopy(_ person: Person) -> Bool {
        let address = person.email.lowercased()
        return messages.contains { $0.ownCopy && $0.from.email.lowercased() == address }
    }

    /// Everyone on the thread, senders first, once each; the sender alone until it is read.
    var participants: [Person] {
        guard !messages.isEmpty else { return sender.map { [$0] } ?? [] }
        var seen = Set<String>()
        return (messages.map(\.from) + messages.flatMap(\.recipients)).filter { seen.insert($0.email).inserted }
    }
}

extension Date {
    /// A time from the engine (milliseconds since 1970).
    nonisolated init(milliseconds: Int64) {
        self.init(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }

    /// The time as the engine takes it.
    nonisolated var milliseconds: Int64 {
        Int64((timeIntervalSince1970 * 1000).rounded())
    }
}
