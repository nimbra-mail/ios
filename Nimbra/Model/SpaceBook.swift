import Foundation
import NimbraCore

/// Spaces kept in memory as the engine keeps them in its settings (core's `settings.rs`):
/// what `SampleEngine` and the tests' fake answer the Space calls with, so the app takes
/// the same path as on the real engine. Without Spaces, every account is listed.
nonisolated struct SpaceBook: Sendable {
    /// In the switcher's order.
    private(set) var spaces: [NimbraCore.Space] = []
    /// The Space shown (`activeSpace`); the first when it names none.
    private var active = ""
    /// Each account's Space, by account id; one with none (or a Space gone) is in the first.
    private var of: [String: String] = [:]
    private var nextID = 1

    /// The id of the Space shown; empty without Spaces.
    var activeID: String {
        guard let first = spaces.first else { return "" }
        return spaces.contains { $0.id == active } ? active : first.id
    }

    /// The Space an account is in; empty without Spaces.
    func space(of account: String) -> String {
        guard let first = spaces.first else { return "" }
        guard let id = of[account], spaces.contains(where: { $0.id == id }) else { return first.id }
        return id
    }

    /// The accounts listed in the Space shown, in their order: every one without Spaces.
    func listed(_ accounts: [String]) -> [String] {
        guard !spaces.isEmpty else { return accounts }
        let shown = activeID
        return accounts.filter { space(of: $0) == shown }
    }

    /// New mail's account in the Space shown: the default when it is in it, else its first.
    func defaultAccount(_ accounts: [(id: String, isDefault: Bool)]) -> String? {
        let listed = listed(accounts.map(\.id))
        return accounts.first { $0.isDefault && listed.contains($0.id) }?.id ?? listed.first
    }

    /// The account with its Space, as `Engine.accounts()` gives it.
    func placing(_ account: NimbraCore.Account) -> NimbraCore.Account {
        var account = account
        account.space = space(of: account.id)
        return account
    }

    /// Writes each account's Space down as it resolves now (core's `pin_spaces`), before a
    /// change: an account with none is in the first Space, and stays in that Space when
    /// another becomes first or is added.
    mutating func pin(_ accounts: [String]) {
        guard !spaces.isEmpty else { return }
        for account in accounts { of[account] = space(of: account) }
    }

    /// An account added while there are Spaces joins the Space shown, as on the Mac.
    mutating func joined(_ account: String) {
        guard !spaces.isEmpty else { return }
        of[account] = activeID
    }

    /// `addSpace`: with no Spaces, a first one named `firstName` holding every account comes
    /// first. The name is one line of at most `spaceNameChars()`, trimmed; empty is refused.
    mutating func add(firstName: String, name: String, icon: String?, color: String?) throws -> String {
        let name = Self.line(name)
        guard !name.isEmpty else { throw NimbraError.Invalid(message: "A Space needs a name.") }
        if spaces.isEmpty {
            let first = NimbraCore.Space(id: newID(), name: Self.line(firstName), icon: nil, color: nil, muted: false)
            spaces = [first]
            active = first.id
            of = [:]
        }
        let space = NimbraCore.Space(id: newID(), name: name, icon: icon, color: Self.kept(color), muted: false)
        spaces.append(space)
        return space.id
    }

    /// `makeSpace`: `add` with accounts in it. Made with no Spaces, the one before it stays, with
    /// a house for icon, only when an account that is on (`isOn`) was left out.
    mutating func make(firstName: String, name: String, icon: String?, color: String?, with moving: [String], isOn: [String]) throws -> String {
        let isFirst = spaces.isEmpty
        let id = try add(firstName: firstName, name: name, icon: icon, color: color)
        for account in moving { try put(account, in: id) }
        if isFirst, let rest = spaces.first?.id {
            if isOn.contains(where: { space(of: $0) == rest }) { spaces[0].icon = "house" } else { try remove(rest) }
        }
        return id
    }

    /// `updateSpace`: its name (an empty one keeps it), icon and colour.
    mutating func update(_ id: String, name: String, icon: String?, color: String?) throws {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { throw Self.noSuchSpace }
        let name = Self.line(name)
        if !name.isEmpty { spaces[index].name = name }
        spaces[index].icon = icon
        spaces[index].color = Self.kept(color)
    }

    /// `removeSpace`: its accounts go to the first Space left. With the last one, there are none.
    mutating func remove(_ id: String) throws {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { throw Self.noSuchSpace }
        let wasShown = activeID == id
        spaces.remove(at: index)
        guard let first = spaces.first else {
            spaces = []
            active = ""
            of = [:]
            return
        }
        for (account, space) in of where space == id { of[account] = first.id }
        if wasShown { active = first.id }
    }

    /// `moveSpace`: to place `to` (past the end is last).
    mutating func move(_ id: String, to: Int) throws {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { throw Self.noSuchSpace }
        let space = spaces.remove(at: index)
        spaces.insert(space, at: min(max(to, 0), spaces.count))
    }

    /// `setAccountSpace`.
    mutating func put(_ account: String, in id: String) throws {
        guard spaces.contains(where: { $0.id == id }) else { throw Self.noSuchSpace }
        of[account] = id
    }

    /// `switchSpace`.
    mutating func show(_ id: String) throws {
        guard spaces.contains(where: { $0.id == id }) else { throw Self.noSuchSpace }
        active = id
    }

    /// `muteSpace`.
    mutating func mute(_ id: String, _ muted: Bool) throws {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { throw Self.noSuchSpace }
        spaces[index].muted = muted
    }

    /// `hideSpaceFromBadge`.
    mutating func hideFromBadge(_ id: String, _ hidden: Bool) throws {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { throw Self.noSuchSpace }
        spaces[index].hiddenFromBadge = hidden
    }

    /// Whether the badge counts an account: its Space is neither muted nor hidden from it.
    func counts(_ account: String) -> Bool {
        let id = space(of: account)
        guard let space = spaces.first(where: { $0.id == id }) else { return true }
        return !space.muted && !space.hiddenFromBadge
    }

    /// Whether an account's Space is muted (its new mail does not notify).
    func isMuted(_ account: String) -> Bool {
        let id = space(of: account)
        return spaces.first { $0.id == id }?.muted ?? false
    }

    private mutating func newID() -> String {
        defer { nextID += 1 }
        return "space-\(nextID)"
    }

    /// One line, at most `spaceNameChars()` Unicode scalars (Rust's `chars`), trimmed, as
    /// the engine keeps a name.
    private static func line(_ name: String) -> String {
        let flat = name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: flat.unicodeScalars.prefix(SpaceName.longest))
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    /// A colour of `colorPalette()`, else none.
    private static func kept(_ color: String?) -> String? {
        guard let color = color?.lowercased() else { return nil }
        return AppModel.palette.contains { $0.hex == color } ? color : nil
    }

    private static let noSuchSpace = NimbraError.Invalid(message: "There is no such Space.")
}
