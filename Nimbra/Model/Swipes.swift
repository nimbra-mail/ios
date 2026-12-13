import Foundation
import NimbraCore

/// What a swipe on a thread's row does, as Settings › Swipe Actions offers it: the Mac's
/// own swipe actions (`swipe.rs`).
nonisolated enum SwipeChoice: String, CaseIterable, Identifiable, Sendable {
    /// No button in that place.
    case none
    /// Out of the inbox (back to it from Done, Spam and Trash).
    case done
    case snooze
    /// To Trash (in Trash, Delete forever, asked first).
    case trash
    /// Read or unread, whichever it is not.
    case read
    /// Starred or not.
    case star

    var id: Self { self }

    /// Its name in Settings.
    var label: LocalizedStringResource {
        switch self {
        case .none: "None"
        case .done: "Done"
        case .snooze: "Snooze"
        case .trash: "Trash"
        case .read: "Read"
        case .star: "Star"
        }
    }
}

/// A button behind a swiped row, as the row shows it: a choice read for the mailbox it is in
/// and the thread's state.
nonisolated enum SwipeButtonKind: Equatable, Sendable {
    case done, moveToInbox, snooze, trash, deleteForever, read, unread, star, unstar
}

/// The swipes' actions, as on the Mac. Right: one button, which a full swipe runs. Left: the
/// button beside the row (`left`) and the one at the edge (`leftFull`), which a full swipe
/// runs. Done to the right and Snooze then Trash to the left unless chosen. Kept on this
/// device, each under its own key (`@AppStorage` reads them too).
nonisolated struct Swipes: Equatable, Sendable {
    var right: SwipeChoice
    var left: SwipeChoice
    var leftFull: SwipeChoice

    /// The defaults' keys.
    enum Key {
        static let right = "Swipe.Right"
        static let left = "Swipe.Left"
        static let leftFull = "Swipe.LeftFull"
    }

    static let standard = Swipes(right: .done, left: .snooze, leftFull: .trash)

    init(right: SwipeChoice, left: SwipeChoice, leftFull: SwipeChoice) {
        self.right = right
        self.left = left
        self.leftFull = leftFull
    }

    /// As kept; the default in a place with nothing kept, or a value this version does not
    /// know (a newer one's).
    init(defaults: UserDefaults) {
        func read(_ key: String, _ standard: SwipeChoice) -> SwipeChoice {
            defaults.string(forKey: key).flatMap(SwipeChoice.init(rawValue:)) ?? standard
        }
        self.init(
            right: read(Key.right, Self.standard.right),
            left: read(Key.left, Self.standard.left),
            leftFull: read(Key.leftFull, Self.standard.leftFull)
        )
    }

    func save(to defaults: UserDefaults) {
        defaults.set(right.rawValue, forKey: Key.right)
        defaults.set(left.rawValue, forKey: Key.left)
        defaults.set(leftFull.rawValue, forKey: Key.leftFull)
    }

    /// The buttons to the right of a row swiped left, from the row out (the outermost last):
    /// no None, and one button where both places have the same action.
    var leftChoices: [SwipeChoice] {
        var out: [SwipeChoice] = []
        for choice in [left, leftFull] where choice != .none && !out.contains(choice) {
            out.append(choice)
        }
        return out
    }

    /// The button to the left of a row swiped right.
    var rightChoices: [SwipeChoice] {
        right == .none ? [] : [right]
    }

    /// The buttons a row in `mailbox` shows, swiped right (`towardsRight`) or left: Done
    /// where it takes the thread out (an inbox) or back in (Done, Spam, Trash) and nowhere
    /// else; Snooze in an inbox only; Trash as Delete forever in Trash; Read and Star as
    /// what they would change the thread to.
    func buttons(towardsRight: Bool, in mailbox: Mailbox, isUnread: Bool, isStarred: Bool) -> [SwipeButtonKind] {
        (towardsRight ? rightChoices : leftChoices).compactMap { choice in
            switch choice {
            case .none: nil
            case .done: mailbox.isInboxLike ? .done : mailbox.restoringAction != nil ? .moveToInbox : nil
            case .snooze: mailbox.isInboxLike ? .snooze : nil
            case .trash: mailbox == .trash ? .deleteForever : .trash
            case .read: isUnread ? .read : .unread
            case .star: isStarred ? .unstar : .star
            }
        }
    }

    /// Whether a full swipe runs the outermost of `buttons`: never Delete forever, which asks
    /// first.
    static func fullSwipes(_ buttons: [SwipeButtonKind], towardsRight: Bool) -> Bool {
        guard let outer = towardsRight ? buttons.first : buttons.last else { return false }
        return outer != .deleteForever
    }
}
