import NimbraCore
import SwiftUI

/// What deleting one of an account's labels or folders does to the mail in it, which the
/// question says before and the toast after, as the Mac does (`Ask::DeleteLabel`).
nonisolated enum LabelDeletion: Hashable, Sendable {
    /// A Gmail label: its mail stays.
    case gmailLabel
    /// A JMAP label: its mail stays (the engine files what only that label held).
    case serverLabel
    /// A tag of an IMAP server, a keyword on its messages: they stay.
    case tag
    /// Proton Mail Bridge's: a label's mail stays, and a folder's stays in All Mail.
    case protonLabel, protonFolder
    /// A folder of an IMAP or Microsoft account: the server deletes the mail in it too.
    case folderWithMail

    /// Whether an account signed in to with a password is on Gmail's servers, where folders
    /// are labels. The engine names no Trash or Sent of theirs, as it does of any other
    /// server's, so a Gmail address read from another server is not taken for one. `roles`
    /// are those known once the server has listed its folders.
    static func isGmail(_ email: String, roles: [RoleFolder]) -> Bool {
        let domain = email.lowercased().split(separator: "@").last
        return (domain == "gmail.com" || domain == "googlemail.com") && roles.allSatisfy { $0.serverLabelId == nil }
    }

    /// The labels among `listed` that an account with folders keeps the mail of: on Gmail's
    /// servers (`onGmail`), all of them.
    static func keepingMail(in listed: [NimbraCore.Label], onGmail: Bool) -> [String: LabelDeletion] {
        listed.reduce(into: [:]) { kept, label in
            if onGmail {
                kept[label.id] = .gmailLabel
            } else if label.tag {
                kept[label.id] = .tag
            } else if let place = label.proton {
                kept[label.id] = place == .folders ? .protonFolder : .protonLabel
            }
        }
    }

    var question: LocalizedStringResource {
        switch self {
        case .gmailLabel: "The label is removed from Gmail. The mail it was on stays where it is."
        case .serverLabel: "The label is removed from your mail server. The mail it was on stays where it is."
        case .tag: "The tag is removed from the mail on your mail server. The mail stays where it is."
        case .protonLabel: "The label is removed from Proton Mail. The mail it was on stays where it is."
        case .protonFolder: "The folder is removed from Proton Mail. The mail in it stays in All Mail."
        case .folderWithMail: "It is a folder on this account’s server: it is deleted with the mail in it."
        }
    }

    var button: LocalizedStringResource {
        switch self {
        case .gmailLabel, .serverLabel, .protonLabel: "Delete label"
        case .tag: "Delete tag"
        case .protonFolder: "Delete folder"
        case .folderWithMail: "Delete folder and mail"
        }
    }

    var done: LocalizedStringResource {
        switch self {
        case .gmailLabel, .serverLabel, .protonLabel: "Label deleted. The mail it was on is still there."
        case .tag: "Tag deleted."
        case .protonFolder: "Folder deleted. The mail it was on is still there."
        case .folderWithMail: "Folder deleted."
        }
    }
}
