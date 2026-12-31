import Foundation

/// What the toast over the tab bar says (the kit's iOS/Toast): an icon, a sentence, and
/// at most one action.
nonisolated struct Toast: Identifiable, Equatable, Sendable {
    nonisolated enum Action: Equatable, Sendable {
        /// Takes a held message back (`AppModel.undoSend`).
        case undoSend(UUID)
        /// Runs the undo given to `AppModel.show(_:undo:)` (Done, a block, a snooze).
        case undo(UUID)
        /// Opens what the toast is about, once (`AppModel.show(_:undo:cancel:open:)`).
        case open(UUID)
        /// Stops what a running action on many conversations has not sent yet
        /// (`AppModel.show(_:undo:cancel:)`); the toast stays up.
        case cancel(UUID)

        /// Z runs it, as Undo in the Message menu.
        var isUndo: Bool {
            switch self {
            case .undoSend, .undo: true
            case .open, .cancel: false
            }
        }
    }

    let id = UUID()
    var icon: NimbraIcon
    var text: String
    var action: Action?
    /// How long it stays; nil keeps it until something replaces it.
    var duration: Duration?
    /// The time its action has (Undo send's window): the toast shows it running out.
    var countdown: ClosedRange<Date>?
    /// Stop, before `action`, while an action on many conversations runs.
    var cancel: Action?
    /// How much of an action on many conversations has gone out (0 to 1): a ring takes the
    /// icon's place while it runs.
    var progress: Double?
    /// Said of a filter (saved, deleted with Undo): Settings shows it while it is open
    /// (`AppModel.settingsToast`).
    var isAboutFilters = false

    init(
        icon: NimbraIcon, text: String, action: Action? = nil, duration: Duration? = .seconds(4),
        countdown: ClosedRange<Date>? = nil, progress: Double? = nil
    ) {
        self.icon = icon
        self.text = text
        self.action = action
        self.duration = duration
        self.countdown = countdown
        self.progress = progress
    }

    /// What a notice that says what happened to someone's mail stays for.
    static let telling = Duration.seconds(8)
}
