import Foundation
import NimbraCore

/// A new thread of an account whose new mail a push shows (Microsoft, while its push is
/// live), held back from the app's own check: the push's notification is on its way, or
/// already showed it (`NotificationLedger`).
nonisolated struct WaitingNote: Codable, Hashable, Sendable {
    let id: String
    let account: String
    let thread: String
    /// The mail's time, or when the check first saw it when that is earlier.
    let since: Date
}

/// Who shows new mail, so it never shows twice: for an account whose push is live, the
/// extension shows it, and the app's check holds back what it finds. A row the push has
/// not shown ten minutes after its mail came (the push was lost, the extension failed) is
/// shown by the app after all: the safety net.
nonisolated enum PushOwnership {
    static let safetyNet: TimeInterval = 10 * 60

    /// The check's named rows the push has not shown yet: they wait. Those it showed go.
    static func waiting(
        _ rows: [NimbraCore.ThreadRow], account: String, now: Date, shownByPush: (_ id: String, _ mailAt: Date) -> Bool
    ) -> [WaitingNote] {
        rows.compactMap { row in
            let owner = row.accountId ?? account
            let id = NotificationID.thread(account: owner, thread: row.id)
            let time = Date(milliseconds: row.timestampMs)
            guard !shownByPush(id, time) else { return nil }
            return WaitingNote(id: id, account: owner, thread: row.id, since: min(time, now))
        }
    }

    /// Adds new waiting rows to those kept (one per id, the earliest kept).
    static func merge(_ kept: [WaitingNote], _ new: [WaitingNote]) -> [WaitingNote] {
        var byID: [String: WaitingNote] = [:]
        for note in kept + new {
            if let old = byID[note.id], old.since <= note.since { continue }
            byID[note.id] = note
        }
        return byID.values.sorted { $0.since < $1.since }
    }

    /// Those past the safety net (to show now, unless the push showed them meanwhile) and
    /// those that wait on.
    static func due(_ waiting: [WaitingNote], now: Date) -> (due: [WaitingNote], waiting: [WaitingNote]) {
        let due = waiting.filter { now.timeIntervalSince($0.since) >= safetyNet }
        return (due, waiting.filter { now.timeIntervalSince($0.since) < safetyNet })
    }
}
