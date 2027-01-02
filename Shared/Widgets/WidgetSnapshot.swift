import Foundation

/// What the Home Screen widgets show, written by the app whenever it changes
/// (`AppModel+Widgets`): a widget opens no engine and asks no server. Kept in the shared
/// Keychain, as `PushSnapshot` is, as it names people and subjects: never in a file.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// An account; or a Space, where a widget lists those (`places`).
    nonisolated struct Account: Codable, Equatable, Sendable, Identifiable {
        let id: String
        /// As the app's lists have it, for VoiceOver.
        let name: String
        /// With room in a small widget, and what tells it apart without colours.
        let short: String
        let letter: String
        var unread: Int
        /// `#rrggbb`; nil with one account, which has no other to be told from.
        var color: String?
        /// The Space it is in; nil without Spaces.
        var space: String?
        /// In a Space muted or kept off the badge: only a widget set to that Space shows it.
        var isAside = false
        /// It has, or had, a key or a certificate: what is kept of its mail may be decrypted.
        var mayDecrypt = false
        /// A Space's, by the name the engine keeps; nil for its letter.
        var icon: String?
    }

    nonisolated struct Space: Codable, Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let icon: String?
        /// `#rrggbb`; nil for the accent.
        let color: String?
    }

    nonisolated struct Conversation: Codable, Equatable, Sendable, Identifiable {
        nonisolated struct ID: Codable, Hashable, Sendable {
            let account: String
            let thread: String
        }

        let id: ID
        let sender: String
        /// Empty for mail that may have come encrypted: only who wrote it shows.
        let subject: String
        let date: Date
        let isUnread: Bool
        let initials: String
        /// The two colours behind the initials.
        let tone: [String]
    }

    /// Done was tapped on a conversation: it has left the widgets, and is archived a little
    /// later, for Undo to only have to let go of it (`AppModel.widgetPressed`).
    nonisolated struct Held: Codable, Equatable, Sendable {
        let id: Conversation.ID
        let sender: String
        let isUnread: Bool
        let since: Date
        /// The conversation's newest email as the widget showed it: Done is not for one that
        /// came after.
        var date: Date?

        /// How long Undo is offered, and how long the change is held: longer, as iOS may be a
        /// little late to take Undo off.
        static let undoLasts: TimeInterval = 6
        static let lasts: TimeInterval = 8
        /// Past it, the app was ended before it could: the inbox is looked at again first.
        static let late: TimeInterval = 60
    }

    /// A conversation that left the inbox, by a widget or in the app: the engine's own list has
    /// it until the inbox is refreshed, and it stays out of the widgets meanwhile.
    nonisolated struct Gone: Codable, Equatable, Sendable {
        let id: Conversation.ID
        /// Its newest email then: with a newer one, it is back.
        let date: Date
        let since: Date
    }

    /// Unread mail in the accounts below that are not aside, as the app icon's badge counts it.
    var unread = 0
    /// In the app's order, without those muted or signed out.
    var accounts: [Account] = []
    /// In the app's order; none without Spaces.
    var spaces: [Space] = []
    /// The newest of every account, newest first: more than a widget has room for, so that the
    /// next one is there as one leaves.
    var conversations: [Conversation] = []
    /// When the newest conversation each account had here came, by id, also once it is done:
    /// an account keeps its place in the Inbox widget until new mail comes.
    var newest: [String: Date] = [:]
    var held: Held?
    /// Done before that, until the engine has taken it: an app that iOS ends goes on with them
    /// the next time it runs.
    var leaving: [Held] = []
    var gone: [Gone] = []

    var pending: [Held] { leaving + (held.map { [$0] } ?? []) }

    /// As the widgets show it: without the conversations done.
    var shown: WidgetSnapshot { pending.reduce(self) { $0.without($1.id, isUnread: $1.isUnread) } }

    /// Without a conversation done from a widget, and what it counted for.
    func without(_ id: Conversation.ID, isUnread: Bool) -> WidgetSnapshot {
        // Gone from the inbox, it is not counted any more.
        guard conversations.contains(where: { $0.id == id }) else { return self }
        var left = self
        left.conversations.removeAll { $0.id == id }
        guard isUnread else { return left }
        let index = accounts.firstIndex { $0.id == id.account }
        if index.map({ !accounts[$0].isAside }) ?? true { left.unread = max(0, unread - 1) }
        if let index { left.accounts[index].unread = max(0, accounts[index].unread - 1) }
        return left
    }

    /// What a widget set to a Space shows: that Space's mail. Set to none, or to one deleted
    /// since: every account's, but those aside.
    func of(space id: String?) -> WidgetSnapshot {
        let space = spaces.first { $0.id == id }
        var part = self
        part.accounts = accounts.filter { space == nil ? !$0.isAside : $0.space == id }
        let kept = Set(part.accounts.map(\.id))
        part.conversations = conversations.filter { kept.contains($0.id.account) }
        if space != nil { part.unread = part.accounts.reduce(0) { $0 + $1.unread } }
        return part
    }

    /// The Spaces of the accounts here, in the app's order, each with the unread mail of its own.
    var places: [Account] {
        spaces.compactMap { space -> Account? in
            let own = accounts.filter { $0.space == space.id }
            guard !own.isEmpty else { return nil }
            return Account(
                id: space.id, name: space.name, short: space.name, letter: space.name.first.map { $0.uppercased() } ?? "",
                unread: own.reduce(0) { $0 + $1.unread }, color: space.color, icon: space.icon
            )
        }
    }

    /// Its own service, apart from what push keeps.
    static let service = "com.riangle.nimbra.widgets"
    private static let item = "snapshot"

    static func load(from secrets: any SharedSecrets) -> WidgetSnapshot? {
        secrets.data(item).flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }

    static func save(_ snapshot: WidgetSnapshot?, to secrets: any SharedSecrets) {
        secrets.set(snapshot.flatMap { try? JSONEncoder().encode($0) }, for: item)
    }
}
