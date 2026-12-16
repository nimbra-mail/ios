import AudioToolbox
import Foundation
import UserNotifications

/// The notification sound options available in Settings.
public enum NotificationSoundOption: String, CaseIterable, Identifiable, Sendable {
    case nimbraChime = "mail.caf"
    case bell = "bell.wav"
    case ping = "ping.wav"
    case chord = "chord.wav"
    case systemDefault = "default"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .nimbraChime: String(localized: "Nimbra Chime (Default)")
        case .bell: String(localized: "Classic Bell")
        case .ping: String(localized: "Gentle Ping")
        case .chord: String(localized: "Subtle Chord")
        case .systemDefault: String(localized: "iOS System Sound")
        }
    }

    public var unNotificationSound: UNNotificationSound? {
        switch self {
        case .systemDefault:
            return .default
        default:
            return UNNotificationSound(named: UNNotificationSoundName(rawValue))
        }
    }

    public static func from(savedName: String?) -> NotificationSoundOption {
        guard let savedName, let option = NotificationSoundOption(rawValue: savedName) else {
            return .nimbraChime
        }
        return option
    }

    /// Plays a short preview chime for Settings.
    @MainActor
    public func preview() {
        if self == .systemDefault {
            AudioServicesPlaySystemSound(1007)
        } else if let url = Bundle.main.url(forResource: (rawValue as NSString).deletingPathExtension, withExtension: (rawValue as NSString).pathExtension) {
            var soundID: SystemSoundID = 0
            AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
            AudioServicesPlaySystemSound(soundID)
        }
    }
}
