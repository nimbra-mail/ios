import Foundation
import NimbraCore

/// How a mailbox reads in Mailboxes and at the top of its list: its name and kit icon, as
/// the Mac's sidebar names and draws them (`app.rs`, `sidebar.rs`).
nonisolated extension Mailbox {
    /// The name of a mailbox every account has; nil for a label (its name is its own). An
    /// inbox category's is the account's to say (`AppModel.title(of:in:)`): here, Gmail's.
    var title: LocalizedStringResource? {
        switch self {
        case .inbox: "Inbox"
        case .split(let category): SplitCategory(category).title(asGmail: true)
        case .priority: SplitCategory.important.title(asGmail: true)
        case .other: SplitCategory.other.title(asGmail: true)
        case .starred: "Starred"
        case .important: "Important"
        case .snoozed: "Snoozed"
        case .reminders: "Reminders"
        case .drafts: "Drafts"
        case .sent: "Sent"
        case .done: "Done"
        case .allMail: "All Mail"
        case .spam: "Spam"
        case .trash: "Trash"
        case .label: nil
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .inbox: .inbox
        case .split(let category): SplitCategory(category).icon
        case .priority: SplitCategory.important.icon
        case .other: SplitCategory.other.icon
        case .starred: .star
        case .important: .activity
        case .snoozed: .clock
        case .reminders: .bell
        case .drafts: .draft
        case .sent: .send
        case .done: .done
        case .allMail: .archive
        case .spam: .ban
        case .trash: .trash
        case .label: .tag
        }
    }

    /// The inbox or one of its categories: Done takes a thread out of it, and Move to a
    /// label moves it (rather than adding the label).
    var isInboxLike: Bool {
        switch self {
        case .inbox, .split, .priority, .other: true
        default: false
        }
    }

    /// What takes a thread out of this mailbox and back to the inbox, where the Mac's Done
    /// does that instead of archiving: Done, Spam, Trash.
    var restoringAction: ThreadAction? {
        switch self {
        case .done: .moveToInbox
        case .spam: .notSpam
        case .trash: .untrash
        default: nil
        }
    }

    /// The label ids whose counts together the row shows, as the Mac does: their unread
    /// threads, or all of them in Drafts. None: no count (Trash, Sent, All Mail).
    var countedLabels: [String] {
        switch self {
        case .inbox: ["INBOX"]
        case .split(let category): SplitCategory(category).labelIDs
        case .priority: SplitCategory.important.labelIDs
        case .other: SplitCategory.other.labelIDs
        case .important: ["IMPORTANT"]
        // Spam's unread, so a real message caught as spam is seen, as on the Mac.
        case .spam: ["SPAM"]
        case .drafts: ["DRAFT"]
        case .label(let id): [id]
        default: []
        }
    }
}

nonisolated extension Mailbox {
    /// The mailbox a search result is in, as the Mac's search shows it (desktop's
    /// `list::mailbox_of`), from the labels every account gives a thread (an IMAP account's
    /// folders are given Gmail's): where it really is first (Trash, Spam), then Inbox,
    /// Drafts, Sent, and otherwise Done. A thread with no labels at all is not guessed at.
    static func found(labels: [String]) -> Mailbox? {
        guard !labels.isEmpty else { return nil }
        if labels.contains("TRASH") { return .trash }
        if labels.contains("SPAM") { return .spam }
        if labels.contains("INBOX") { return .inbox }
        if labels.contains("DRAFT") { return .drafts }
        if labels.contains("SENT") { return .sent }
        return .done
    }
}
