import Foundation

/// A thread taken out of a listing here (Done, Trash, snoozed, blocked, moved), before the
/// server's own listing shows it gone. Gmail lists a thread in its old mailbox for a few
/// seconds after it was moved, and a refresh that started before the change brings back
/// what was listed then: either would put the thread back after it left. So what left is
/// kept out of whatever that listing brings, until a fresh listing agrees or a while has
/// passed, as on the Mac (`pending.rs`).
nonisolated struct LeftListing: Sendable, Equatable {
    let key: ListingKey
    let id: MailThread.ID
    let at: Date
}

extension AppModel {
    /// How long a thread is kept out at most: the server's listing has caught up long before.
    static let leftKept: TimeInterval = 120

    /// `id` left these listings here.
    func noteLeft(_ id: MailThread.ID, from keys: some Sequence<ListingKey>) {
        let now = clock.now()
        for key in keys {
            left.removeAll { $0.key == key && $0.id == id }
            left.append(LeftListing(key: key, id: id, at: now))
        }
    }

    /// `id` is back where it was, or the change that took it out was refused or undone:
    /// listings show it again as they bring it.
    func forgetLeft(_ id: MailThread.ID) {
        left.removeAll { $0.id == id }
    }

    /// What `id` had in Trash or Spam was deleted for good: any of it left elsewhere is
    /// listed there again as the server brings it.
    func forgetLeftOutsideBins(_ id: MailThread.ID) {
        left.removeAll { $0.id == id && $0.key.mailbox != .trash && $0.key.mailbox != .spam }
    }

    /// `threads`, as listing `key` brings them, without those that left it lately.
    /// `fresh`: the server's whole listing, just fetched; a thread it no longer has is
    /// gone there too, and is no longer kept out. `since`: when it was read
    /// (`startListing`); what was changed here later stays changed.
    func keepingOutLeft(_ threads: [MailThread], in key: ListingKey, fresh: Bool, since: Int, account: Account.ID? = nil) -> [MailThread] {
        let threads = keepingChanged(threads, since: since)
        let now = clock.now()
        left.removeAll { now.timeIntervalSince($0.at) >= Self.leftKept }
        let gone = Set(left.lazy.filter { $0.key == key }.map(\.id))
        guard !gone.isEmpty else { return threads }
        if fresh {
            let listed = Set(threads.map(\.id))
            left.removeAll { $0.key == key && (account == nil || $0.id.account == account) && !listed.contains($0.id) }
        }
        return threads.filter { !gone.contains($0.id) }
    }
}
