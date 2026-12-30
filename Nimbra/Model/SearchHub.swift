import Foundation
import NimbraCore

/// What Search has at hand before anything is typed: the people the mail is from most, the
/// files that came last, the drafts to finish and the mail read last. All from what this
/// device keeps.
nonisolated struct SearchHub: Sendable {
    /// Whose they are.
    var accounts: [Account.ID] = []
    var people: [FoundPerson] = []
    var files: [FoundFile] = []
    var drafts: [MailThread] = []
    var read: [ReadThread] = []

    var isEmpty: Bool { people.isEmpty && files.isEmpty && drafts.isEmpty && read.isEmpty }
}

/// One of Search's shelves, opened in full: the field then looks in it alone.
nonisolated enum SearchShelf: Hashable, Sendable {
    case people, files, drafts, read
    /// The people again, to choose who the mail is from (the From filter).
    case senders

    var title: LocalizedStringResource {
        switch self {
        case .people: "People"
        case .files: "Files"
        case .drafts: "Drafts"
        case .read: "Recently read"
        case .senders: "From"
        }
    }
}

/// A file in mail kept on the device, and the mail it came in.
nonisolated struct FoundFile: Identifiable, Hashable, Sendable {
    let attachment: Attachment
    let thread: MailThread.ID
    let subject: String
    let from: Person
    let date: Date

    var id: String { [thread.account, attachment.messageID, attachment.attachmentID, attachment.name].joined(separator: "\u{1F}") }

    /// Its name without the extension, which its badge says; its mail's subject for one
    /// named by a machine ("image001").
    var title: String {
        let name = (attachment.name as NSString).deletingPathExtension
        if name.isEmpty { return attachment.name }
        let bare = name.lowercased().filter { !$0.isNumber && !" -_()".contains($0) }
        return ["image", "img", "unnamed", "noname", "attachment"].contains(bare) && !subject.isEmpty ? subject : name
    }

    var isImage: Bool { attachment.mime.lowercased().hasPrefix("image/") }

    /// Whether its name, its sender or its mail's subject has every word.
    func matches(_ words: String) -> Bool {
        SearchHub.has(words, in: [attachment.name, from.name, from.email, subject])
    }

    /// The files of a thread's messages. Not those of an encrypted message, whose names the
    /// device shows only where it is open, nor keys, signatures, invitations (a file in
    /// every meeting's mail) and a signature's logo.
    static func files(in messages: [Message], of thread: MailThread) -> [FoundFile] {
        messages.filter { $0.bin == nil }.flatMap { message in
            message.attachments
                .filter { !$0.isSealed && !isOpenpgpKeyFile(mime: $0.mime) && !isKeptOut($0) }
                .map { FoundFile(attachment: $0, thread: thread.id, subject: thread.subject, from: message.from, date: message.date) }
        }
    }

    private static func isKeptOut(_ file: Attachment) -> Bool {
        let mime = file.mime.lowercased()
        // A picture this small is a signature's logo.
        let isLogo = mime.hasPrefix("image/") && file.size < .init(value: 15, unit: .kilobytes)
        return isLogo || mime.hasSuffix("-signature") || ["text/calendar", "application/ics"].contains(mime)
    }
}

/// A thread opened on this device: which, and when. Never its words, which stay in the mail.
nonisolated struct ReadMail: Codable, Equatable, Sendable {
    let account: String
    let thread: String
    let at: Date

    var id: MailThread.ID { MailThread.ID(account: account, thread: thread) }
}

/// The same with its row, to show.
nonisolated struct ReadThread: Identifiable, Hashable, Sendable {
    let thread: MailThread
    let at: Date

    var id: MailThread.ID { thread.id }
}

nonisolated extension SearchHub {
    /// Whether the texts have every word typed.
    static func has(_ words: String, in texts: [String]) -> Bool {
        let text = texts.joined(separator: " ")
        return words.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }
}

nonisolated extension MailThread {
    /// Whether its row (who, subject, start of the message) has every word typed.
    func matches(_ words: String) -> Bool {
        let people = [sender].compactMap(\.self) + senders + recipients
        return SearchHub.has(words, in: people.flatMap { [$0.name, $0.email] } + [subject, snippet])
    }
}
