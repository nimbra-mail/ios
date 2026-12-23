import NimbraCore
import SwiftUI

/// Split Inbox: Gmail's own inbox categories, as the Mac app shows them. Accounts with
/// their own servers have none: their inbox is one list. Updates has Gmail's Forums and
/// Social mail too, as the engine lists it.
nonisolated enum SplitCategory: CaseIterable, Identifiable, Hashable, Sendable {
    case primary, updates, promotions

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .primary: "Primary"
        case .updates: "Updates"
        case .promotions: "Promotions"
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .primary: .users
        case .updates: .bell
        case .promotions: .tag
        }
    }

    /// Gmail's label for the category, which also names it where the place is kept.
    var labelID: String {
        switch self {
        case .primary: "CATEGORY_PERSONAL"
        case .updates: "CATEGORY_UPDATES"
        case .promotions: "CATEGORY_PROMOTIONS"
        }
    }

    /// Gmail's labels in the category, whose unread counts together are the chip's.
    var labelIDs: [String] {
        self == .updates ? [labelID, "CATEGORY_FORUMS", "CATEGORY_SOCIAL"] : [labelID]
    }

    /// The engine's mailbox for the category: the inbox threads in it.
    var mailbox: Mailbox {
        switch self {
        case .primary: .split(category: .primary)
        case .updates: .split(category: .updates)
        case .promotions: .split(category: .promotions)
        }
    }
}
