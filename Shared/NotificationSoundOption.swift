import Foundation
import UserNotifications

/// The sounds a notification can play (Settings › Notifications › Notification sound), by
/// the file in the app's bundle each plays. The app and its Notification Service Extension
/// both read it: the choice reaches the extension in the `PushSnapshot`.
nonisolated enum NotificationSoundOption: String, CaseIterable, Identifiable, Sendable {
    /// Nimbra's chime, the Mac's (Resources/mail.caf).
    case nimbraChime = "mail.caf"
    case bell = "bell.wav"
    case ping = "ping.wav"
    case chord = "chord.wav"
    /// The iOS notification sound.
    case systemDefault = "default"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .nimbraChime: String(localized: "Nimbra Chime (Default)")
        case .bell: String(localized: "Classic Bell")
        case .ping: String(localized: "Gentle Ping")
        case .chord: String(localized: "Subtle Chord")
        case .systemDefault: String(localized: "iOS System Sound")
        }
    }

    /// What the notification plays.
    var notificationSound: UNNotificationSound {
        self == .systemDefault ? .default : UNNotificationSound(named: UNNotificationSoundName(rawValue))
    }

    /// The option saved as `savedName`; Nimbra's chime when none is saved, or the name is
    /// not one of them.
    static func from(savedName: String?) -> NotificationSoundOption {
        savedName.flatMap(Self.init(rawValue:)) ?? .nimbraChime
    }
}
