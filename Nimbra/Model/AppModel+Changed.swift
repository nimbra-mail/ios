import Foundation
import NimbraCore

/// A thread marked read or unread, or starred or not, here. A listing read from the engine
/// before it had the change brings the row as it was, and would undo on screen what was just
/// done: the change is made again on what such a listing brings (`keepingChanged`).
struct ChangedRow {
    let id: UUID
    let thread: MailThread.ID
    let change: (inout MailThread) -> Void
    let at: Date
    /// When the engine had it, in `listingTurn`s; nil until it answers.
    var hadAt: Int?
}

extension ThreadAction {
    /// What it changes of a row that stays listed; nil for the others.
    var rowChange: ((inout MailThread) -> Void)? {
        switch self {
        case .markRead: { $0.isUnread = false }
        case .markUnread: { $0.isUnread = true }
        case .star: { $0.isStarred = true }
        case .unstar: { $0.isStarred = false }
        default: nil
        }
    }
}

extension AppModel {
    /// The turn of a listing about to be read, given back to `keepingOutLeft` with what it
    /// brings.
    func startListing() -> Int {
        listingTurn += 1
        return listingTurn
    }

    /// `action` is shown on `threads` and about to go to the engine; the id it gives each is
    /// then for `hadChange` or `forgetChange`.
    func noteChanged(_ threads: [MailThread.ID], _ action: ThreadAction) -> [MailThread.ID: UUID] {
        let now = clock.now()
        // No listing is that long on its way: one read since has the change.
        changed.removeAll { $0.hadAt != nil && now.timeIntervalSince($0.at) >= Self.leftKept }
        guard let change = action.rowChange else { return [:] }
        var noted: [MailThread.ID: UUID] = [:]
        for thread in threads {
            let row = ChangedRow(id: UUID(), thread: thread, change: change, at: now)
            changed.append(row)
            noted[thread] = row.id
        }
        return noted
    }

    /// The engine has these: a listing read from now on does too.
    func hadChange(_ ids: some Collection<UUID>) {
        guard !ids.isEmpty else { return }
        let (ids, turn) = (Set(ids), startListing())
        for index in changed.indices where ids.contains(changed[index].id) { changed[index].hadAt = turn }
    }

    /// Refused, or never sent: listings show what they bring.
    func forgetChange(_ ids: some Collection<UUID>) {
        guard !ids.isEmpty else { return }
        let ids = Set(ids)
        changed.removeAll { ids.contains($0.id) }
    }

    /// `threads`, as a listing read at `since` brings them, with what was changed here later.
    func keepingChanged(_ threads: [MailThread], since: Int) -> [MailThread] {
        let later = Dictionary(grouping: changed.filter { $0.hadAt.map { $0 > since } ?? true }, by: \.thread)
        guard !later.isEmpty else { return threads }
        return threads.map { thread in
            guard let changes = later[thread.id] else { return thread }
            return changes.reduce(into: thread) { row, next in next.change(&row) }
        }
    }
}
