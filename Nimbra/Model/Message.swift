import Foundation
import NimbraCore

/// One message in a thread.
nonisolated struct Message: Identifiable, Hashable, Sendable {
    let id: String
    let from: Person
    let to: [Person]
    // MARK: Reading · details
    /// Who it was copied to.
    var cc: [Person] = []
    /// Who it went to unseen: only ever on the account's own messages.
    var bcc: [Person] = []
    /// Where replies go, when it is not the sender.
    var replyTo: Person?
    let date: Date
    let body: String
    var attachments: [Attachment] = []
    // MARK: Reading
    /// The body as the engine's reader blocks (headings, lists, quotes, links, images).
    /// Empty: `body` is shown as it is.
    var blocks: [TextBlock] = []
    /// The original HTML, for the locked-down web view (`MailWebView`).
    var html: String?
    /// Where to unsubscribe (`https:` or `mailto:`), from List-Unsubscribe.
    var unsubscribe: String?
    /// Whether the receiving server vouched for the sender, for their picture.
    var authenticity: Authenticity = .unknown
    /// The account's own copy of what the user wrote (its Sent or Drafts): it shows the
    /// account's picture with no check.
    var ownCopy = false
    /// In Trash or Spam (nil anywhere else): a conversation sets it aside outside that
    /// mailbox, as Gmail does (`MailThread.aside`).
    var bin: MessageBin?
    /// Not read yet when the thread was read: a conversation opens on its unread messages
    /// (`Folding.opening`).
    var unread = false
    /// Written but not sent, whoever wrote it: it says "Draft" beside its sender.
    var isDraft = false
    // MARK: Signing and encrypting
    /// What the engine found of its signature and its encryption; nil for ordinary mail.
    var security: MessageSecurity?
    /// The Subject its encryption hid (OpenPGP): the one to show of the conversation.
    var protectedSubject: String?

    init(
        id: String = UUID().uuidString, from: Person, to: [Person], cc: [Person] = [], bcc: [Person] = [],
        replyTo: Person? = nil, date: Date, body: String,
        attachments: [Attachment] = [], blocks: [TextBlock] = [], html: String? = nil, unsubscribe: String? = nil,
        authenticity: Authenticity = .unknown, ownCopy: Bool = false, unread: Bool = false
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.replyTo = replyTo
        self.date = date
        self.body = body
        self.attachments = attachments
        self.blocks = blocks
        self.html = html
        self.unsubscribe = unsubscribe
        self.authenticity = authenticity
        self.ownCopy = ownCopy
        self.unread = unread
    }

    /// A message as the engine parsed it: its plain text, and its files.
    init(_ message: MailMessage) {
        self.init(
            id: message.messageId.isEmpty ? UUID().uuidString : message.messageId,
            from: Person(message.from),
            to: message.to.map(Person.init),
            cc: message.cc.map(Person.init),
            bcc: message.bcc.map(Person.init),
            replyTo: message.replyTo.map(Person.init),
            date: Date(milliseconds: message.timestampMs),
            body: message.text,
            attachments: message.attachments.map(Attachment.init),
            blocks: message.blocks,
            html: message.html,
            unsubscribe: message.unsubscribe,
            authenticity: message.authenticity,
            ownCopy: message.ownCopy,
            unread: message.unread
        )
        bin = message.bin
        isDraft = message.draft
        security = message.security
        protectedSubject = message.protectedSubject
        // Its files are as private as it is, once downloaded.
        if isSealed {
            for index in attachments.indices { attachments[index].isSealed = true }
        }
    }

    /// Everyone it went to that the others could see: To, then Cc.
    var recipients: [Person] { to + cc }

    /// Whether Reply all reaches someone Reply does not (`answerReach`).
    func canReplyAll(ownAddresses: [String]) -> Bool {
        let reach = answerReach(ownAddresses: ownAddresses)
        return !reach.all.subtracting(reach.reply).isEmpty
    }

    /// The addresses Reply goes to, and those Reply all does, by the engine's addressing
    /// (core's `composing.rs`): never the account's own addresses (`ownAddresses`, its
    /// own and its aliases), each address once, any case. On the account's own message
    /// Reply already goes to every To, so only its Cc and Bcc can add anyone; on anyone
    /// else's it goes to the Reply-To (else the sender), and Reply all adds To and Cc.
    func answerReach(ownAddresses: [String]) -> (reply: Set<String>, all: Set<String>) {
        func normalized(_ address: String) -> String {
            address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let own = Set(ownAddresses.map(normalized))
        func others(_ people: [Person]) -> Set<String> {
            Set(people.map { normalized($0.email) }.filter { !$0.isEmpty }).subtracting(own)
        }
        let sender = normalized(from.email)
        if own.contains(sender) {
            return (others(to), others(to + cc + bcc))
        }
        let replyAddress = replyTo.map { normalized($0.email) } ?? ""
        let reply = replyAddress.isEmpty ? sender : replyAddress
        guard !reply.isEmpty else { return ([], []) }
        return ([reply], others(recipients).union([reply]))
    }

    /// The first line with words in it, for a folded message.
    var preview: String {
        lines.first ?? ""
    }

    /// Its lines with words in them, run together, without the greeting: a row's snippet.
    var summary: String {
        lines.joined(separator: " ")
    }

    private var lines: [String] {
        body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasSuffix(",") }
    }
}

/// A file sent with a message.
nonisolated struct Attachment: Hashable, Sendable {
    let name: String
    let kind: String
    let size: Measurement<UnitInformationStorage>
    // MARK: Reading
    /// Where the engine finds it (`downloadAttachment`): its message and its own id.
    var messageID = ""
    var attachmentID = ""
    var mime = "application/octet-stream"
    /// It came in an encrypted message: shared from memory, never as a file (`AttachmentDownload`).
    var isSealed = false

    init(name: String, kind: String, size: Measurement<UnitInformationStorage>, messageID: String = "", attachmentID: String = "", mime: String = "application/octet-stream") {
        self.name = name
        self.kind = kind
        self.size = size
        self.messageID = messageID
        self.attachmentID = attachmentID
        self.mime = mime
    }

    /// The engine's file: its kind is its extension ("PDF"), else what its type says.
    init(_ info: AttachmentInfo) {
        let ext = (info.name as NSString).pathExtension
        let kind = ext.isEmpty ? (info.mime.split(separator: "/").last.map(String.init) ?? info.mime) : ext
        self.init(
            name: info.name, kind: kind.uppercased(), size: .init(value: Double(info.size), unit: .bytes),
            messageID: info.messageId, attachmentID: info.attachmentId, mime: info.mime
        )
    }
}
