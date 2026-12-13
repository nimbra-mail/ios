import Foundation

/// What a thread's related mail is found by, as the Mac's Find Related (desktop's
/// `finder::Related`): the other person's mail, everything with them, or the subject.
nonisolated enum RelatedMail: CaseIterable, Sendable {
    /// Mail the other person sent (`from:`).
    case from
    /// Everything exchanged with them, both ways (`with:`).
    case with
    /// Mail whose subject has the same words, Re: and Fwd: aside.
    case subject

    /// The person a thread's related mail is about: whoever sent its newest message, or
    /// when that was the user (`isOwn`), the first other person it went to (`others`).
    static func person(sender: String?, others: [String], isOwn: (String) -> Bool) -> String? {
        let sender = sender?.trimmingCharacters(in: .whitespaces) ?? ""
        if !sender.isEmpty, !isOwn(sender) { return sender }
        return others
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !isOwn($0) }
    }

    /// The search for `self` about `person` (from `person(sender:others:isOwn:)`) or
    /// `subject`, in the engine's words (Gmail's, which every account understands). Nil when
    /// the thread has no one else or no subject to go by.
    func query(person: String?, subject: String) -> String? {
        let person = person?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        return switch self {
        case .from: person.map { "from:\($0)" }
        case .with: person.map { "with:\($0)" }
        case .subject: Self.subjectQuery(subject)
        }
    }

    /// The most words of a subject a subject search takes: enough to find the conversation,
    /// short of a search providers refuse.
    static let subjectWords = 8

    /// Each word of the subject as a `subject:` of its own: every provider takes those (IMAP
    /// and JMAP split a search at its spaces), and a reply's subject with words around the
    /// original's is still found.
    static func subjectQuery(_ subject: String) -> String? {
        let words = topic(subject)
            .split(whereSeparator: \.isWhitespace)
            .map { word in
                String(word.filter { $0 != "\"" })
                    .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            }
            .filter { !$0.isEmpty }
            .prefix(subjectWords)
        guard !words.isEmpty else { return nil }
        return words.map { "subject:\($0)" }.joined(separator: " ")
    }

    /// The reply and forward marks mail commonly puts before a subject, in its languages.
    private static let marks: Set<String> = [
        "re", "fw", "fwd", "aw", "wg", "sv", "vs", "vb", "tr", "rv", "antw", "odp", "res", "enc",
        "ynt", "ilt", "rif", "doorst",
    ]

    /// A subject without the reply and forward marks before it ("Re:", "Fwd:", "AW:",
    /// "RE[2]:", repeated).
    static func topic(_ subject: String) -> String {
        var rest = subject.trimmingCharacters(in: .whitespaces)
        while let colon = rest.firstIndex(of: ":") {
            // "RE[2]" and "Re(3)" count, as some clients number replies.
            let mark = rest[..<colon]
                .trimmingCharacters(in: .whitespaces)
                .replacing(/[0-9\[\]()]+$/, with: "")
                .lowercased()
            guard marks.contains(mark) else { break }
            rest = String(rest[rest.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        return rest
    }

    /// The longest address a menu item shows whole, in characters.
    static let shownLength = 32

    /// `address` as a menu item shows it: whole up to `shownLength` characters, else cut
    /// with "…" from the end of the name before "@", so the domain stays (and from the end
    /// of a domain too long by itself). The search always takes the whole address.
    static func shown(_ address: String) -> String {
        guard address.count > shownLength else { return address }
        func cut(_ text: Substring, keep: Int) -> String { text.prefix(keep) + "…" }
        if let at = address.lastIndex(of: "@") {
            let domain = address[address.index(after: at)...]
            if domain.count + 4 < shownLength {
                return cut(address[..<at], keep: shownLength - 2 - domain.count) + "@" + domain
            }
        }
        return cut(address[...], keep: shownLength - 1)
    }
}

private nonisolated extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// The search's "Trash and Spam" switch: the engine's `in:anywhere` (core 0.1.65), which
/// every account understands.
nonisolated enum SearchAnywhere {
    static let word = "in:anywhere"

    /// Whether a search looks in Trash and Spam too: it has `in:anywhere`, in any case.
    static func isIn(_ query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).contains { $0.lowercased() == word }
    }

    /// The search the account is asked for `typed`: with `in:anywhere` added when the
    /// switch is on (unless typed already).
    static func query(_ typed: String, anywhere: Bool) -> String {
        anywhere && !isIn(typed) ? "\(typed) \(word)" : typed
    }
}
