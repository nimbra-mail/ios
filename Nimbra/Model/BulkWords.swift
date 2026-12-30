import Foundation
import NimbraCore

/// What the toast says of an action on many conversations: while it runs ("Moving 600 to
/// “Receipts”…"), then how it went ("600 moved to “Receipts”"), with what was refused or
/// stopped, as the Mac's queue words them (Figma: Action queue · Toast).
nonisolated enum BulkWords {
    static func running(_ action: BulkAction, count: Int, undoing: Bool) -> String {
        if undoing { return String(localized: "Undoing \(count)…") }
        return switch action {
        case .apply(.done): String(localized: "Marking \(count) done…")
        case .apply(.trash): String(localized: "Moving \(count) to trash…")
        case .apply(.spam): String(localized: "Reporting \(count) as spam…")
        case .apply(.markRead): String(localized: "Marking \(count) as read…")
        case .apply(.markUnread): String(localized: "Marking \(count) as unread…")
        case .apply(.star): String(localized: "Starring \(count)…")
        case .apply(.unstar): String(localized: "Removing the star from \(count)…")
        case .restore(.untrash, _), .apply(.untrash): String(localized: "Restoring \(count)…")
        case .restore, .apply: String(localized: "Moving \(count) to inbox…")
        case .label(let label): String(localized: "Labelling \(count) “\(label.name)”…")
        case .unlabel(let label): String(localized: "Taking “\(label.name)” off \(count)…")
        case .move(let label, _), .unmove(let label, _): String(localized: "Moving \(count) to “\(label.name)”…")
        case .snooze, .unsnooze: String(localized: "Snoozing \(count)…")
        }
    }

    static func finished(_ action: BulkAction, count: Int, now: Date) -> String {
        switch action {
        case .apply(.done): String(localized: "\(count) marked done")
        case .apply(.trash): String(localized: "\(count) moved to trash")
        case .apply(.spam): String(localized: "\(count) reported as spam")
        case .apply(.markRead): String(localized: "\(count) marked as read")
        case .apply(.markUnread): String(localized: "\(count) marked as unread")
        case .apply(.star): String(localized: "\(count) starred")
        case .apply(.unstar): String(localized: "Star removed from \(count)")
        case .restore(.untrash, _), .apply(.untrash): String(localized: "\(count) restored")
        case .restore, .apply, .unsnooze: String(localized: "\(count) moved to inbox")
        case .label(let label): String(localized: "\(count) labelled “\(label.name)”")
        case .unlabel(let label): String(localized: "“\(label.name)” taken off \(count)")
        case .move(let label, _), .unmove(let label, _): String(localized: "\(count) moved to “\(label.name)”")
        case .snooze(let until, let onlyIfNoReply):
            onlyIfNoReply
                ? String(localized: "\(count) reminders for \(SnoozeTimeText.hint(until, now: now)) if nobody replies")
                : String(localized: "\(count) snoozed until \(SnoozeTimeText.hint(until, now: now))")
        }
    }

    /// How a job went: what was made, what Cancel stopped, and what the server refused
    /// (with the first reason).
    static func summary(_ result: BulkResult, undoing: Bool, isWhole: Bool = true, now: Date) -> String {
        var words: [String] = []
        let made = result.went.count
        if made > 0 {
            if undoing {
                let whole = result.failed.isEmpty && result.stopped.isEmpty
                words.append(whole ? String(localized: "Undone") : String(localized: "\(made) undone"))
            } else if !isWhole, result.action == .apply(.markRead) {
                words.append(String(localized: "Marked the first \(made) as read"))
            } else {
                words.append(finished(result.action, count: made, now: now))
            }
        }
        if !result.stopped.isEmpty {
            words.append(String(localized: "\(result.stopped.count) stopped before they went out"))
        }
        if let reason = result.failed.first?.reason {
            let shown = reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            words.append(String(localized: "\(result.failed.count) couldn’t be changed: \(shown)"))
        }
        return words.joined(separator: ". ")
    }
}
