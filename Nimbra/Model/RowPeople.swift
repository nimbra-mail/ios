import Foundation

/// Who a list's row names, as the Mac's rows do: everyone who wrote in the conversation,
/// newest first (in Sent and Drafts, who it goes to), the user last and once. Two are
/// named, the rest counted.
nonisolated struct RowPeople: Hashable, Sendable {
    /// Someone the row names; `isOwn` for one of the account's own addresses.
    nonisolated struct Named: Hashable, Sendable {
        let person: Person
        let isOwn: Bool
    }

    let named: [Named]
    /// How many more there are than the row names.
    let more: Int

    /// How many people a row names and shows the faces of.
    private static let most = 2

    /// Who `thread`'s row names: its `recipients` in Sent and Drafts, else its senders;
    /// `own` are the addresses its account sends from. Nil for a row that does not know them
    /// yet (kept by an earlier version), or that has none (a draft to no one), which names
    /// its sender as before.
    init?(_ thread: MailThread, recipients: Bool, own: [String]) {
        let people = (recipients ? thread.recipients : thread.senders).filter { person in
            !Self.trimmed(person.name).isEmpty || !Self.trimmed(person.email).isEmpty
        }
        guard !people.isEmpty else { return nil }
        let addresses = Set(own.map { $0.lowercased() })
        var mine: Named?
        var all: [Named] = []
        for person in people {
            if addresses.contains(Self.trimmed(person.email).lowercased()) {
                mine = mine ?? Named(person: person, isOwn: true)
            } else {
                all.append(Named(person: person, isOwn: false))
            }
        }
        if let mine { all.append(mine) }
        named = Array(all.prefix(Self.most))
        more = max(0, all.count - Self.most)
    }

    /// The names on the row: one person's whole, two by their first names; `me` for the user.
    func names(me: String) -> String {
        named.map { shown($0, me: me) }.joined(separator: ", ")
    }

    /// Whose faces the avatar shows: the user's own only when no one else is named.
    var faces: [Named] {
        named.count > 1 ? named.filter { !$0.isOwn } : named
    }

    private func shown(_ one: Named, me: String) -> String {
        if one.isOwn { return me }
        let name = Self.trimmed(one.person.name)
        let address = Self.trimmed(one.person.email)
        guard named.count > 1 else { return name.isEmpty ? address : name }
        // An address alone: what is before the @.
        guard !name.isEmpty else { return address.split(separator: "@").first.map(String.init) ?? address }
        // "Lima, Ana" is Ana.
        let given = name.split(separator: ",", maxSplits: 1).dropFirst().first.map { Self.trimmed(String($0)) } ?? ""
        let whole = given.isEmpty ? name : given
        return whole.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? whole
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
