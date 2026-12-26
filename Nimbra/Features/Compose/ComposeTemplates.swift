import SwiftUI

/// The templates over a message being written: whether the panel has the keyboard's place,
/// how tall that is, and what is asked over it.
@Observable
final class ComposeTemplates {
    /// What follows the search, once its sheet has gone.
    enum AfterSearch {
        case insert(SavedTemplate)
        case save
    }

    /// The panel's list, kept apart from the search's.
    let shelf = TemplateShelf()
    private(set) var isShown = false
    /// The search is up, over the message.
    var isSearching = false
    /// Save as template asks for a name.
    var isNaming = false
    var afterSearch: AfterSearch?
    /// What was saved, or why nothing can be, over the bar.
    private(set) var toast: Toast?

    // MARK: The keyboard's place

    /// How tall the keyboard and the panel are together, over the safe area.
    private var room: CGFloat = 0
    /// How much of the composer the keyboard covers now, over the safe area.
    private var keyboard: CGFloat = 0
    @ObservationIgnored private var lastKeyboard: CGFloat?
    /// The bottom safe area as it is, keyboard included.
    @ObservationIgnored private var bottom: CGFloat = 0
    @ObservationIgnored private var resting = Resting(height: 0, bottom: 0)

    /// The composer without a keyboard: its height, and the bottom safe area.
    nonisolated struct Resting: Equatable, Sendable {
        let height: CGFloat
        let bottom: CGFloat
    }

    /// Less is a hardware keyboard's bar, not a keyboard.
    private static let smallestKeyboard: CGFloat = 150
    /// When no keyboard was up yet.
    private static let usualKeyboard: CGFloat = 302

    /// The panel's own height, whole.
    var panelHeight: CGFloat { room }
    /// What shows of it: the panel rises as the keyboard leaves, and the bar over them stays.
    var shownHeight: CGFloat { max(0, room - keyboard) }

    func bottomChanged(_ bottom: CGFloat) {
        self.bottom = bottom
        measure()
    }

    func restingChanged(_ resting: Resting) {
        self.resting = resting
        measure()
    }

    private func measure() {
        let height = max(0, bottom - resting.bottom)
        keyboard = height
        guard height >= Self.smallestKeyboard else { return }
        lastKeyboard = height
        // The keyboard is back in the panel's place.
        if !isShown { room = 0 }
    }

    func show() {
        let tallest = resting.height > 0 ? resting.height * 0.55 : .infinity
        withAnimation(.smooth(duration: 0.25)) {
            room = lastKeyboard ?? min(Self.usualKeyboard, tallest)
            isShown = true
        }
    }

    /// Gives its place back to the keyboard, which takes it as it comes; with none (a
    /// hardware keyboard), to the message.
    func leave() {
        guard isShown else { return }
        isShown = false
        shelf.settle()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !isShown, room > 0 { withAnimation(.smooth(duration: 0.25)) { room = 0 } }
        }
    }

    // MARK: Words over the bar

    func say(_ toast: Toast) {
        withAnimation(.smooth(duration: 0.25)) { self.toast = toast }
        guard let duration = toast.duration else { return }
        Task {
            try? await Task.sleep(for: duration)
            if self.toast?.id == toast.id { withAnimation(.smooth(duration: 0.25)) { self.toast = nil } }
        }
    }
}
