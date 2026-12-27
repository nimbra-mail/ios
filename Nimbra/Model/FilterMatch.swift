import Foundation

/// What a filter looks for, as its page shows it: lines that must all match ("and"), each
/// with values of which one is enough ("or"). It is written as the engine's search and read
/// back from it (`docs/architecture.md`, Filters), so a filter made elsewhere opens here too.
nonisolated struct FilterMatch: Equatable, Sendable {
    /// What a line looks at.
    enum Kind: String, CaseIterable, Sendable {
        case from, to, subject
        /// Words anywhere, and whatever fits no other line, as it was typed.
        case words
        /// Words that leave mail out: each of them, so there is one such line at most.
        case without
        case attachment

        /// Whether a filter can have several lines of it.
        var repeats: Bool { self != .without && self != .attachment }
    }

    struct Line: Identifiable, Equatable, Sendable {
        let id: UUID
        let kind: Kind
        var values: [String]
        /// Still in the field, not a value yet: it counts all the same.
        var typed = ""

        init(id: UUID = UUID(), kind: Kind, values: [String] = [], typed: String = "") {
            self.id = id
            self.kind = kind
            self.values = values
            self.typed = typed
        }

        /// Its values and what is typed, each once.
        var all: [String] { FilterMatch.unique(values + FilterMatch.values(typed, for: kind)) }

        /// Makes what is typed a value.
        mutating func keep() {
            values = all
            typed = ""
        }

        /// Whether it asks for anything yet.
        var isEmpty: Bool { kind != .attachment && all.isEmpty }

        /// The line as the engine's search has it; empty when there is nothing in it.
        var query: String {
            switch kind {
            case .attachment: "has:attachment"
            case .without: all.map { "-" + FilterMatch.quoted($0) }.joined(separator: " ")
            case .words: all.map(FilterMatch.word).joined(separator: " OR ")
            case .from, .to, .subject: all.map { "\(kind.rawValue):" + FilterMatch.quoted($0) }.joined(separator: " OR ")
            }
        }
    }

    var lines: [Line]

    init(lines: [Line] = []) {
        self.lines = lines
    }

    // MARK: Writing

    /// The engine's search for these lines.
    var query: String {
        lines.map(\.query).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The longest search the engine reads, in bytes (`query::MAX_LEN`).
    static let longest = 500

    /// What was typed as values: one, or several with a comma or OR between them; trimmed, and
    /// without quotes, which only the search needs. In Has the words, search words
    /// (`is:unread`, `-draft`) stay as typed, and one typed in quotes to be found as it is
    /// ("-20%") keeps them.
    static func values(_ typed: String, for kind: Kind) -> [String] {
        let line = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let isQuoted = line.contains("\"")
        return " \(line) ".components(separatedBy: " OR ")
            .flatMap { isQuoted ? [$0] : $0.components(separatedBy: ",") }
            .compactMap { part in
                let part = closed(part.trimmingCharacters(in: .whitespaces))
                if kind == .words, isSearch(part) { return part }
                let plain = part.replacing("\"", with: "").trimmingCharacters(in: .whitespaces)
                guard !plain.isEmpty else { return nil }
                return kind == .words ? literal(plain) : plain
            }
    }

    /// A word to find as it is, in Has the words: in quotes when it looks like a search word.
    private static func literal(_ plain: String) -> String {
        plain.hasPrefix("-") || key(of: plain) != nil ? "\"\(plain)\"" : plain
    }

    /// With the quote left open closed, so what follows stays out of it.
    private static func closed(_ text: String) -> String {
        text.count { $0 == "\"" }.isMultiple(of: 2) ? text : text + "\""
    }

    /// Each value once, whatever its case, in order.
    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0.lowercased()).inserted }
    }

    /// A value of Has the words, in the search: as typed when it is one of search's own words
    /// (or was read as such), else quoted when it needs it.
    private static func word(_ value: String) -> String {
        value.hasPrefix("\"") || isSearch(value) ? value : quoted(value)
    }

    /// A value in the search: in quotes when it has a space or would read as something else.
    static func quoted(_ value: String) -> String {
        let value = value.replacing("\"", with: "")
        return value.contains(where: \.isWhitespace) || misreads(value) ? "\"\(value)\"" : value
    }

    /// Whether the search language reads the value as more than a word.
    private static func misreads(_ value: String) -> Bool {
        value.hasPrefix("-") || value == "OR" || value == "AND" || key(of: value) != nil
            || value.contains { "(){}".contains($0) }
    }

    /// Whether it is one of search's own words, `is:unread`, or one left out, `-from:ana` or
    /// `-draft` (a minus right before it, as the engine reads it).
    private static func isSearch(_ value: String) -> Bool {
        if value.hasPrefix("-") { return value.dropFirst().first.map { !$0.isWhitespace } ?? false }
        return key(of: value) != nil
    }

    /// The search word a value starts with (`from`), when it is one.
    private static func key(of value: String) -> String? {
        guard let colon = value.firstIndex(of: ":") else { return nil }
        let key = value[..<colon].lowercased()
        return keys.contains(key) ? key : nil
    }

    /// The words the engine reads before a colon (`query::is_key`).
    private static let keys: Set<String> = [
        "from", "to", "cc", "bcc", "with", "subject", "in", "label", "is", "has", "filename", "before", "after", "since",
        "older_than", "newer_than", "older", "newer",
        "category", "larger", "smaller", "size", "deliveredto", "list", "rfc822msgid", "around",
    ]

    // MARK: Reading

    /// The lines of a search. Each group of it ("a OR b") is a line; one that fits no line of
    /// its own (mixed words, a date, a mailbox) is a Has the words line that writes the same.
    init(query: String) {
        lines = []
        for group in Self.groups(query) {
            let line = Self.line(group)
            if let line, !line.kind.repeats, let there = lines.firstIndex(where: { $0.kind == line.kind }) {
                lines[there].values = Self.unique(lines[there].values + line.values)
            } else if let line {
                lines.append(line)
            }
        }
    }

    private static func line(_ group: [Term]) -> Line? {
        guard let first = group.first else { return nil }
        let plain = group.allSatisfy { !$0.not }
        if group.count == 1, first.not, first.key == nil {
            return Line(kind: .without, values: [first.value])
        }
        if plain, group.allSatisfy({ $0.key == "has" && ["attachment", "attachments"].contains($0.value.lowercased()) }) {
            return Line(kind: .attachment)
        }
        if plain, let kind = first.key.flatMap(Kind.init), [.from, .to, .subject].contains(kind), group.allSatisfy({ $0.key == first.key }) {
            return Line(kind: kind, values: unique(group.map(\.value)))
        }
        return Line(kind: .words, values: unique(group.map { $0.key == nil && !$0.not ? literal($0.value.replacing("\"", with: "")) : $0.raw }))
    }

    /// One word of a search.
    private struct Term {
        var not: Bool
        var key: String?
        var value: String
        /// As typed, with its `-`.
        var raw: String
        var isQuoted: Bool
    }

    /// The search's words, those with OR between them together, as the engine reads them
    /// (`query::parse`).
    private static func groups(_ query: String) -> [[Term]] {
        var groups: [[Term]] = []
        var or = false
        var tokens = ArraySlice(tokens(query))
        while let token = tokens.popFirst() {
            guard case .term(var term) = token else {
                or = !groups.isEmpty
                continue
            }
            if !term.isQuoted, ["before", "after", "since"].contains(term.key) { takeDate(into: &term, from: &tokens) }
            guard !term.value.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if or { groups[groups.count - 1].append(term) } else { groups.append([term]) }
            or = false
        }
        return groups
    }

    /// A date of several words is one: `since:15 March 2026` takes the two words after it, up
    /// to its year.
    private static func takeDate(into term: inout Term, from tokens: inout ArraySlice<Token>) {
        func hasYear(_ text: String) -> Bool { text.split { !$0.isNumber }.contains { $0.count == 4 } }
        guard !hasYear(term.value) else { return }
        var words: [String] = []
        for token in tokens.prefix(2) {
            guard case .term(let next) = token, !next.not, next.key == nil, !next.isQuoted else { return }
            words.append(next.value)
            guard hasYear(next.value) else { continue }
            let rest = " " + words.joined(separator: " ")
            term.value += rest
            term.raw += rest
            tokens = tokens.dropFirst(words.count)
            return
        }
    }

    private enum Token {
        case or
        case term(Term)
    }

    private static func tokens(_ query: String) -> [Token] {
        var tokens: [Token] = []
        var rest = Substring(closed(query.split(whereSeparator: \.isWhitespace).joined(separator: " ")))
        /// Up to the closing quote, which goes too.
        func takeQuoted() -> String {
            let value = rest.prefix { $0 != "\"" }
            rest = rest.dropFirst(value.count).dropFirst()
            return String(value)
        }
        while !rest.isEmpty {
            if rest.first == " " {
                rest.removeFirst()
                continue
            }
            let start = rest
            let not = rest.first == "-" && rest.dropFirst().first.map { $0 != " " } == true
            if not { rest.removeFirst() }
            func raw() -> String { String(start[..<rest.startIndex]) }
            if rest.first == "\"" {
                rest.removeFirst()
                let value = takeQuoted()
                tokens.append(.term(Term(not: not, value: value, raw: raw(), isQuoted: true)))
                continue
            }
            let word = String(rest.prefix { $0 != " " })
            if let key = key(of: word) {
                rest = rest.dropFirst(key.count + 1)
                let isQuoted = rest.first == "\""
                let value: String
                if isQuoted {
                    rest.removeFirst()
                    value = takeQuoted()
                } else {
                    value = String(word.dropFirst(key.count + 1))
                    rest = rest.dropFirst(value.count)
                }
                tokens.append(.term(Term(not: not, key: key, value: value, raw: raw(), isQuoted: isQuoted)))
                continue
            }
            rest = rest.dropFirst(word.count)
            switch word {
            case "OR" where !not: tokens.append(.or)
            case "AND" where !not: break
            default: tokens.append(.term(Term(not: not, value: word, raw: raw(), isQuoted: false)))
            }
        }
        return tokens
    }
}
