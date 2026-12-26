import Foundation
import NimbraCore

/// What a row of the Scheduled list says of its message, from its draft: the engine's list
/// has its time and its subject only.
nonisolated struct ScheduledPreview: Equatable, Sendable {
    /// Who it goes to, To then Cc; who gets a Bcc is never shown in a list.
    var people: [Person]
    var subject: String
    var snippet: String

    /// `names`: the names known here for addresses the draft has bare, by lowercased address.
    init(_ draft: DraftMessage, names: [String: String] = [:]) {
        self.init(to: draft.to, cc: draft.cc, subject: draft.subject, body: draft.body, names: names)
    }

    /// The same of a message just written, by the names it had before.
    init(_ message: OutgoingMessage, before: ScheduledPreview?) {
        let known = (before?.people ?? []).filter { $0.name != $0.email }.map { ($0.email.lowercased(), $0.name) }
        self.init(
            to: message.to, cc: message.cc, subject: message.subject, body: message.body,
            names: Dictionary(known, uniquingKeysWith: { first, _ in first })
        )
    }

    private init(to: String, cc: String, subject: String, body: String, names: [String: String]) {
        people = (Recipients.people(to) + Recipients.people(cc)).map { person in
            guard person.name == person.email, let name = names[person.email.lowercased()] else { return person }
            return Person(name: name, email: person.email)
        }
        self.subject = subject
        let own = DraftPreview.ownPart(body)
        snippet = String(own.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.length))
    }

    /// The Mac's.
    private static let length = 140
}
