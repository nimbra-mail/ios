import Foundation

/// What a finger moving on the Spaces does: opens the row out of the button and picks along
/// it, scrolls the open row, picks along an open row with nothing to scroll, or picks an
/// account in the column that rises from the button.
nonisolated enum SpaceDrag: Equatable, Sendable {
    case slide, scroll, choose

    /// A finger that moved this far is no longer a tap or a hold.
    static let threshold: CGFloat = 8

    /// `chooses`: the finger held the button, or went up from it, with accounts to choose.
    init(wasOpen: Bool, scrolls: Bool, chooses: Bool = false) {
        self = wasOpen ? (scrolls ? .scroll : .slide) : chooses ? .choose : .slide
    }
}

/// Press and slide: the Space under the finger, picked when it lifts.
nonisolated struct SpaceSlide: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case pick(Int)
        /// New Space.
        case add
        /// The finger hardly left the button: the row stays open, as after a tap.
        case stay
        /// It lifted well above the bar.
        case cancel
        /// One of the accounts in the column, by its stop.
        case stop(Int)
    }

    private(set) var target: SpaceRow.Target?
    /// The row opens under the finger that pressed the button: what comes there counts only
    /// once the finger has been somewhere else.
    private(set) var hasLeftButton: Bool

    init(current: Int, wasOpen: Bool) {
        target = .space(current)
        hasLeftButton = wasOpen
    }

    /// The Space shown under the finger.
    var space: Int? {
        if case .space(let index) = target { index } else { nil }
    }

    /// True when something else is under the finger now. `isOnButton`: it is where the round
    /// button was.
    mutating func move(to next: SpaceRow.Target?, isOnButton: Bool = false) -> Bool {
        if !hasLeftButton, isOnButton, next != nil { return false }
        hasLeftButton = true
        guard next != target else { return false }
        target = next
        return true
    }

    var outcome: Outcome {
        guard hasLeftButton else { return .stay }
        return switch target {
        case .space(let index): .pick(index)
        case .add: .add
        case nil: .cancel
        }
    }
}
