import Foundation

/// How a large Inbox widget lays out the mail of several accounts: each conversation under its
/// Space or its account, and those it has no room for, counted below. As the Mac's (`arranged`).
nonisolated struct WidgetGroups: Equatable, Sendable {
    nonisolated struct Group: Equatable, Sendable {
        let account: WidgetSnapshot.Account
        let conversations: [WidgetSnapshot.Conversation]
    }

    var groups: [Group] = []
    /// Those with unread mail and no conversation above.
    var rest: [WidgetSnapshot.Account] = []

    /// The most Spaces or accounts with conversations under each.
    static let most = 3

    /// Under `places`, the snapshot's Spaces, else under its accounts. Nothing with one account
    /// and no Space: there is none to tell it from.
    init(_ snapshot: WidgetSnapshot, places: [WidgetSnapshot.Account] = [], room: Int) {
        let headings = places.isEmpty ? snapshot.accounts : places
        guard headings.count > 1 || !places.isEmpty else { return }
        // Each account's heading.
        let under = Dictionary(snapshot.accounts.map { ($0.id, places.isEmpty ? $0.id : $0.space ?? "") }) { first, _ in first }
        var newest: [String: Date] = [:]
        for (account, date) in snapshot.newest {
            guard let heading = under[account] else { continue }
            newest[heading] = max(date, newest[heading] ?? .distantPast)
        }
        let ordered = headings.sorted {
            let (first, second) = (newest[$0.id] ?? .distantPast, newest[$1.id] ?? .distantPast)
            return first == second ? $0.id < $1.id : first > second
        }
        let inboxes = ordered
            .map { account in (account, snapshot.conversations.filter { under[$0.id.account] == account.id }) }
            .filter { !$0.1.isEmpty }
            .prefix(Self.most)
        let listed = Set(inboxes.map(\.0.id))
        rest = headings.filter { $0.unread > 0 && !listed.contains($0.id) }

        // One each, then another each, for as long as there is room. The accounts named below
        // take the place of one.
        var left = room - (inboxes.count == Self.most && !rest.isEmpty ? 1 : 0)
        var taken = Array(repeating: 0, count: inboxes.count)
        for place in 0..<room {
            for (index, inbox) in inboxes.enumerated() where left > 0 && inbox.1.count > place {
                taken[index] += 1
                left -= 1
            }
        }
        groups = zip(inboxes, taken).map { Group(account: $0.0, conversations: Array($0.1.prefix($1))) }
    }
}
