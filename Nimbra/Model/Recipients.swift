import Foundation
import NimbraCore

/// Addresses as the To, Cc and Bcc fields take them, as the Mac does: a comma or a
/// semicolon ends one, "Name <address>" keeps the address, and each is a chip once.
nonisolated enum Recipients {
    /// Takes the finished addresses out of what is typed. `all` finishes the last one too
    /// (leaving the field, Return); otherwise what follows the last separator is still
    /// being typed. What is not an address stays in the text, to be fixed.
    static func chipify(_ text: String, into chips: [String], all: Bool) -> (chips: [String], rest: String) {
        var parts = text.split(separator: /[,;]/, omittingEmptySubsequences: false).map(String.init)
        let last = all ? "" : (parts.popLast() ?? "")
        var chips = chips
        var kept: [String] = []
        for part in parts {
            let part = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            let address = address(of: part)
            if isEmailAddress(text: address) {
                if !chips.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) {
                    chips.append(address)
                }
            } else {
                kept.append(part)
            }
        }
        var rest = kept.joined(separator: ", ")
        let typing = last.drop { $0.isWhitespace }
        if !typing.isEmpty {
            if !rest.isEmpty { rest += ", " }
            rest += typing
        }
        return (chips, rest)
    }

    /// The first thing typed in a field that is not an address, if any.
    static func mistake(in text: String) -> String? {
        text.split(separator: /[,;]/)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !isEmailAddress(text: address(of: $0)) }
    }

    /// The bare address of "Name <address>", or the text itself.
    static func address(of text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = text.lastIndex(of: "<"), let close = text.lastIndex(of: ">"), open < close {
            return text[text.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// A field as the engine takes it.
    static func field(_ chips: [String], typing: String = "") -> String {
        let typing = typing.trimmingCharacters(in: .whitespacesAndNewlines)
        return (chips + (typing.isEmpty ? [] : [typing])).joined(separator: ", ")
    }

    /// A saved field's people, by name where it has one ("Kovač, Mira" <mira@x.com>: a comma
    /// in quotes ends no address), else by address.
    static func people(_ field: String) -> [Person] {
        var parts = [""]
        var isQuoted = false
        for character in field {
            if character == "\"" { isQuoted.toggle() }
            if !isQuoted, character == "," || character == ";" {
                parts.append("")
            } else {
                parts[parts.count - 1].append(character)
            }
        }
        return parts.compactMap { part -> Person? in
            let email = Self.address(of: part)
            guard !email.isEmpty else { return nil }
            var name = ""
            if let open = part.lastIndex(of: "<") {
                name = part[..<open].trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespacesAndNewlines))
            }
            return Person(name: name.isEmpty ? email : name, email: email)
        }
    }

    /// Everyone in the three fields, each address with its field.
    static func addressees(to: String, cc: String, bcc: String) -> Set<String> {
        Set([("to", to), ("cc", cc), ("bcc", bcc)].flatMap { name, field in
            people(field).map { "\(name):\($0.email.lowercased())" }
        })
    }

    /// A saved field ("a@x.com, Ben <b@y.com>") as chips.
    static func chips(_ field: String) -> [String] {
        let found = chipify(field, into: [], all: true)
        return found.rest.isEmpty ? found.chips : found.chips + [found.rest]
    }
}
