import Foundation

/// What Search is narrowed to by the chips under its field, so nobody has to know the
/// search words: who the mail is from, how old it is, files, unread, Trash and Spam. The
/// server is asked with the search words they stand for; the field keeps only what was typed.
nonisolated struct SearchFilters: Codable, Equatable, Sendable {
    /// Whose mail: from them, or all the mail exchanged with them (a person picked in People).
    struct Who: Codable, Equatable, Sendable {
        var name: String
        /// Their address, or the words typed for them.
        var address: String
        var isAnyDirection: Bool
        /// The search for them.
        var query: String

        /// Mail from what was typed, or from a person.
        static func from(_ address: String, name: String = "") -> Who {
            Who(name: name, address: address, isAnyDirection: false, query: "from:" + FilterMatch.quoted(address))
        }

        /// The name, or the address of someone without one.
        var shown: String { name.isEmpty ? address : name }

        /// Whether a listed thread is theirs, from what its row says.
        func matches(_ thread: MailThread) -> Bool {
            let from = [thread.sender].compactMap(\.self) + thread.senders
            let people = isAnyDirection ? from + thread.recipients : from
            return people.contains {
                $0.email.localizedStandardContains(address) || (!isAnyDirection && $0.name.localizedStandardContains(address))
            }
        }
    }

    /// How far back.
    enum Age: String, Codable, CaseIterable, Identifiable, Sendable {
        case week, month, year

        var id: Self { self }

        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .year: 365
            }
        }

        var query: String { "newer_than:\(days)d" }

        var title: LocalizedStringResource {
            switch self {
            case .week: "Last 7 days"
            case .month: "Last 30 days"
            case .year: "Last 12 months"
            }
        }
    }

    var who: Who?
    var age: Age?
    var hasFile = false
    var isUnread = false
    /// Trash and Spam are searched too (the Mac's switch of that name).
    var anywhere = false

    /// Whether they ask for anything by themselves: looking in Trash and Spam does not.
    var isEmpty: Bool { who == nil && age == nil && !hasFile && !isUnread }

    /// The search the server is asked: what was typed, then the words of each filter.
    func query(_ typed: String) -> String {
        let words = [
            Self.closed(typed), who?.query ?? "", age?.query ?? "", hasFile ? "has:attachment" : "", isUnread ? "is:unread" : "",
        ]
        return SearchAnywhere.query(words.filter { !$0.isEmpty }.joined(separator: " "), anywhere: anywhere)
    }

    /// What was typed with the phrase still open in it closed, so the words added after are not
    /// read as part of it. A quote inside a word (5") opens none, as the engine reads it.
    private static func closed(_ typed: String) -> String {
        var isOpen = false
        var before: Character = " "
        for character in typed {
            if character == "\"" { isOpen = !isOpen && (before.isWhitespace || "-:({".contains(before)) }
            before = character
        }
        return isOpen ? typed + "\"" : typed
    }

    /// Whether a thread listed on the device passes, so what shows before the server answers
    /// is never something the filters leave out.
    func allows(_ thread: MailThread, now: Date = .now) -> Bool {
        if let who, !who.matches(thread) { return false }
        if let age, thread.date < now.addingTimeInterval(-Double(age.days) * 86_400) { return false }
        if hasFile, thread.hasAttachments != true { return false }
        return !isUnread || thread.isUnread
    }
}
