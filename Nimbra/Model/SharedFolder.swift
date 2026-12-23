import Foundation
import NimbraCore

/// A folder of a mailbox shared with the account (a Microsoft 365 shared mailbox, another
/// user's folders on an IMAP or JMAP server), beside its own.
nonisolated struct SharedFolder: Identifiable, Hashable, Sendable {
    let label: MailLabel
    /// The shared mailbox's id, the same for each of its folders.
    let group: String
    /// The shared mailbox's name ("support@example.com").
    let mailbox: String
    /// What it is for there; nil for an ordinary folder.
    let role: SharedRole?

    var id: String { label.id }

    /// Its name at the top of its list and on its row: what it is for, else its own.
    var title: String { role.map { String(localized: $0.title) } ?? label.name }

    /// The account's shared folders among the labels its server listed.
    static func all(in labels: [NimbraCore.Label]) -> [SharedFolder] {
        labels.filter { $0.shared != nil }.enumerated().compactMap { index, label in
            label.shared.map { place in
                SharedFolder(
                    label: MailLabel(id: label.id, name: label.name, index: index, color: label.color),
                    group: place.group, mailbox: place.name, role: place.role
                )
            }
        }
    }
}

nonisolated extension SharedRole {
    /// The account's own mailbox that does the same: its name and icon stand for the shared
    /// one, as on the Mac.
    var icon: NimbraIcon {
        switch self {
        case .inbox: .inbox
        case .sent: .send
        case .drafts: .draft
        case .trash: .trash
        case .spam: .ban
        case .archive: .archive
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .inbox: "Inbox"
        case .sent: "Sent"
        case .drafts: "Drafts"
        case .trash: "Trash"
        case .spam: "Spam"
        case .archive: "Archive"
        }
    }

    /// Its place in the shared mailbox's folders.
    var order: Int {
        switch self {
        case .inbox: 0
        case .drafts: 1
        case .sent: 2
        case .archive: 3
        case .spam: 4
        case .trash: 5
        }
    }
}
