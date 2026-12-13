import Foundation

/// A button on a new mail's notification, as the Mac offers them (Settings › Notifications ›
/// Notification buttons, core's `NotificationAction`): Done, Mark as read and Delete, in that
/// order. Each runs without opening the app (`AppModel.answerNotification`).
nonisolated enum NotificationButton: String, CaseIterable, Sendable {
    /// Out of the inbox: the Mac's Archive.
    case done
    case markRead = "read"
    /// Moves the thread to Trash.
    case trash

    /// The buttons shown until a person chooses: Done and Mark as read, as on the Mac.
    static let standard: [NotificationButton] = [.done, .markRead]

    /// The notification action's identifier (`SystemNotifier`), kept as it was for Done and
    /// Mark as read so answers to notifications shown before still work.
    var identifier: String { rawValue }

    /// `buttons` with `button` shown or not, in `allCases`' order, each once.
    static func setting(_ button: NotificationButton, on: Bool, in buttons: [NotificationButton]) -> [NotificationButton] {
        var kept = Set(buttons)
        if on { kept.insert(button) } else { kept.remove(button) }
        return allCases.filter(kept.contains)
    }

    /// The buttons kept as saved: unknown ones (a later version's) and repeats left out, in
    /// `allCases`' order.
    static func saved(_ names: [String]) -> [NotificationButton] {
        let kept = Set(names.compactMap(NotificationButton.init(rawValue:)))
        return allCases.filter(kept.contains)
    }
}
