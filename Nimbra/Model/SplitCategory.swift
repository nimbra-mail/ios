import NimbraCore
import SwiftUI

/// A category an inbox is divided in, in the order the Mac shows them: People, Notifications
/// and Newsletters, or Important and Other, as the account's style has it (`CategoryStyle`).
/// Off, as it is until the person chooses, the inbox is one list.
nonisolated enum SplitCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    /// The engine's `Priority`: people and one-off system mail. Never Gmail's `Important`.
    case important
    case primary
    /// Gmail's Forums and Social mail too, as the engine lists it.
    case updates
    case promotions
    case other

    var id: Self { self }

    /// What the Categories style divides an inbox in.
    static let categories: [SplitCategory] = [.primary, .updates, .promotions]

    var title: LocalizedStringResource {
        switch self {
        case .important: "Important"
        case .primary: "People"
        case .updates: .notificationsCategory
        case .promotions: "Newsletters"
        case .other: "Other"
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .important: .zap
        case .primary: .users
        case .updates: .bell
        case .promotions: .tag
        case .other: .archive
        }
    }

    /// The one that matters most in its style: its unread count stands out.
    var isForemost: Bool { self == .primary || self == .important }

    /// What names it where the place is kept (`PlaceStore`): Gmail's label for the ones it has.
    var saved: String {
        switch self {
        case .important: "priority"
        case .primary: "CATEGORY_PERSONAL"
        case .updates: "CATEGORY_UPDATES"
        case .promotions: "CATEGORY_PROMOTIONS"
        case .other: "other"
        }
    }

    /// The category a kept place names; nil for one this version does not know: the whole inbox.
    init?(saved: String) {
        guard let known = Self.allCases.first(where: { $0.saved == saved }) else { return nil }
        self = known
    }

    /// The labels whose unread counts together are the category's.
    var labelIDs: [String] {
        switch self {
        case .important: ["CATEGORY_PERSONAL", "CATEGORY_UPDATES"]
        case .primary: ["CATEGORY_PERSONAL"]
        case .updates: ["CATEGORY_UPDATES", "CATEGORY_FORUMS", "CATEGORY_SOCIAL"]
        case .promotions: ["CATEGORY_PROMOTIONS"]
        case .other: ["CATEGORY_FORUMS", "CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL"]
        }
    }

    /// The engine's mailbox for the category: the inbox threads in it.
    var mailbox: Mailbox {
        switch self {
        case .important: .priority
        case .primary: .split(category: .primary)
        case .updates: .split(category: .updates)
        case .promotions: .split(category: .promotions)
        case .other: .other
        }
    }

    /// The category a mailbox lists; nil for any other mailbox.
    init?(_ mailbox: Mailbox) {
        switch mailbox {
        case .split(let category): self.init(category)
        case .priority: self = .important
        case .other: self = .other
        default: return nil
        }
    }

    /// The app's category for the engine's.
    init(_ category: NimbraCore.SplitCategory) {
        self = switch category {
        case .primary: .primary
        // The engine lists Gmail's Social mail in Updates.
        case .updates, .social: .updates
        case .promotions: .promotions
        }
    }
}

nonisolated extension LocalizedStringResource {
    /// The Notifications category. Not the word of Settings › Notifications: German has a
    /// shorter one, Apple's own, which leaves room for the other boxes.
    static let notificationsCategory = LocalizedStringResource(
        "Notifications (inbox category)", defaultValue: "Notifications", comment: "The inbox category for automated mail, beside People and Newsletters. Keep it short."
    )
}
