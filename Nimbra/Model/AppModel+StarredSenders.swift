import Foundation
import NimbraCore

/// Starred senders (Settings › Lists and swipes), as the Mac's: Star sender and Stop starring
/// sender with their Undo, and the Starred section, which Collapse starred emails cuts to
/// the newest. New mail is
/// starred by the engine, which also takes a blocked sender off the list.
extension AppModel {
    /// The Starred section's newest conversations listed, with Collapse starred emails on.
    nonisolated static let starredShown = 3
    /// The engine's most senders on the list.
    nonisolated static let mostStarredSenders = 500

    /// The longest address a menu item or a notice shows whole, as the Mac's.
    nonisolated static let shownAddressLength = 32

    /// `address` as a menu item or a notice shows it: cut with "…" from the end of the name
    /// before "@" so the domain stays, and from the end of a domain too long by itself.
    nonisolated static func shownAddress(_ address: String) -> String {
        guard address.count > shownAddressLength else { return address }
        let parts = address.split(separator: "@")
        if parts.count == 2, parts[1].count + 4 < shownAddressLength {
            return "\(parts[0].prefix(shownAddressLength - 2 - parts[1].count))…@\(parts[1])"
        }
        return address.prefix(shownAddressLength - 1) + "…"
    }

    /// The list, as the engine keeps it. Memory.
    func loadStarredSenders() async {
        if let list = await engine(work: { $0.starredSenders() }) { starredSenders = list }
    }

    /// Who can be starred from a conversation: each sender on it who is not you, the latest
    /// first, three at most. None where Star sender is not offered.
    func starrableSenders(of id: MailThread.ID) -> [Person] {
        guard preferences.starredSendersOn, !isWaiting(id), let thread = thread(id) else { return [] }
        let own = Set(allAccounts.flatMap(\.addresses).map { $0.lowercased() })
        var seen = own
        let people = [thread.sender].compactMap(\.self) + thread.senders + thread.messages.reversed().map(\.from)
        return Array(people.filter { isEmailAddress(text: $0.email) && seen.insert($0.email.lowercased()).inserted }.prefix(3))
    }

    /// Whom a conversation's Star sender is about: the latest who is not you, or a sender
    /// group's own, by its row's `group` address.
    func starrableSender(of id: MailThread.ID, group: String? = nil) -> Person? {
        let people = starrableSenders(of: id)
        guard let group else { return people.first }
        return people.first { $0.email.caseInsensitiveCompare(group) == .orderedSame }
    }

    func isStarredSender(_ address: String) -> Bool {
        starredSenders.contains { $0.address.caseInsensitiveCompare(address) == .orderedSame }
    }

    /// Star sender, or Stop starring sender: `from` one of the conversation's senders, the
    /// latest one when not said.
    func toggleStarSender(of id: MailThread.ID, from: Person? = nil) async {
        guard let person = from ?? starrableSender(of: id) else { return }
        let address = person.email.lowercased()
        if isStarredSender(address) {
            await removeStarredSender(address, inSettings: false)
        } else {
            await starSender(address, on: id)
        }
    }

    /// Adds the sender and stars the conversation; Undo takes back both, the star only where
    /// there was none. A refused star leaves the sender listed.
    private func starSender(_ address: String, on id: MailThread.ID) async {
        guard starredSenders.count < Self.mostStarredSenders else {
            show(Toast(icon: .alert, text: String(localized: "You can have at most 500 starred senders"), duration: Toast.telling))
            return
        }
        guard await engine(report: true, work: { try $0.starSender(address: address) }) != nil else { return }
        await loadStarredSenders()
        let wasStarred = thread(id)?.isStarred ?? false
        show(Toast(icon: .star, text: String(localized: "\(Self.shownAddress(address)) added to starred senders"), duration: .seconds(6))) { [weak self] in
            guard let self, await engine(report: true, work: { try $0.unstarSender(address: address) }) != nil else { return }
            await loadStarredSenders()
            // Not listed anywhere now, it is unstarred all the same.
            if !wasStarred, thread(id)?.isStarred != false {
                await act(id, .unstar) { $0.isStarred = false }
            }
        }
        if !wasStarred { await act(id, .star) { $0.isStarred = true } }
    }

    /// Takes a sender off the list from Settings; every star stays.
    func removeStarredSender(_ address: String) async {
        await removeStarredSender(address, inSettings: true)
    }

    private func removeStarredSender(_ address: String, inSettings: Bool) async {
        let removed = await engine(report: true, work: { try $0.unstarSender(address: address) })
        await loadStarredSenders()
        guard let gone = removed ?? nil else { return }
        var toast = Toast(icon: .starMinus, text: String(localized: "\(Self.shownAddress(address)) removed from starred senders"), duration: .seconds(6))
        toast.isForSettings = inSettings
        show(toast) { [weak self] in
            await self?.engine(report: true, work: { try $0.restoreStarredSender(sender: gone) })
            await self?.loadStarredSenders()
        }
    }

    // MARK: The Starred section

    /// The Inbox as it lists (`ThreadGroup.inbox`): with Starred senders on, the Starred
    /// section has a ground of its own; with Collapse starred emails on, it has the newest
    /// only, and the open (`keeping`) and picked conversations.
    func inboxLayout(_ threads: [MailThread], starredFirst: Bool, keeping: Set<MailThread.ID> = []) -> InboxLayout {
        var layout = ThreadGroup.inbox(threads, starredFirst: starredFirst)
        guard let starred = layout.starred else { return layout }
        layout.isStarredMarked = preferences.starredSendersOn
        guard preferences.collapseStarred else { return layout }
        layout.hasMoreStarred = starred.count > Self.starredShown
        let picked = selection?.key == inboxKey ? selection?.ids ?? [] : []
        layout.starred = starred.enumerated().filter { index, thread in
            index < Self.starredShown || keeping.contains(thread.id) || picked.contains(thread.id)
        }.map(\.element)
        return layout
    }

    /// The Inbox's `threads` without those the Starred section leaves to Show all.
    func listedInInbox(_ threads: [MailThread], keeping: Set<MailThread.ID> = []) -> [MailThread] {
        let starredFirst = deviceDefaults.string(forKey: InboxType.key) == InboxType.starredFirst.rawValue
        let layout = inboxLayout(threads, starredFirst: starredFirst, keeping: keeping)
        guard layout.hasMoreStarred else { return threads }
        let shown = Set(layout.starred?.map(\.id) ?? [])
        return threads.filter { !$0.isStarred || shown.contains($0.id) }
    }

    /// The Inbox's rows in the order it shows them: the Starred section, then the rest.
    func asInInbox(_ rows: [ListEntry]) -> [ListEntry] {
        let starredFirst = deviceDefaults.string(forKey: InboxType.key) == InboxType.starredFirst.rawValue
        let layout = ThreadGroup.inbox(rows.map(\.thread), starredFirst: starredFirst)
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ((layout.starred ?? []) + layout.groups.flatMap(\.threads)).compactMap { byID[$0.id] }
    }

    /// The starred conversation that moves up into the Starred section once `id`, one of
    /// those it lists, leaves; none otherwise.
    func movingUp(after id: MailThread.ID, in choice: ListChoice) -> Set<MailThread.ID> {
        let starredFirst = deviceDefaults.string(forKey: InboxType.key) == InboxType.starredFirst.rawValue
        guard choice == .inbox, preferences.collapseStarred,
              let starred = ThreadGroup.inbox(threads(in: choice), starredFirst: starredFirst).starred,
              starred.prefix(Self.starredShown).contains(where: { $0.id == id })
        else { return [] }
        return Set(starred.dropFirst(Self.starredShown).prefix(1).map(\.id))
    }

    /// Show all under the Starred section: the Starred mailbox, of the inbox shown.
    func showAllStarred() {
        guard let key = inboxKey else { return }
        let starred = key.isEveryAccount ? .every(.starred) : ListingKey(account: key.account, mailbox: .starred)
        unreadStarred = inboxFilter == .unread ? starred : nil
        requestedList = .listing(starred)
    }
}
