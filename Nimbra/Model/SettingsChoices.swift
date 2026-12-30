import Foundation
import NimbraCore
import SwiftUI

/// How often Nimbra checks for mail while it is open, as on the Mac.
nonisolated enum CheckInterval: UInt32, CaseIterable, Identifiable, Sendable {
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60
    case fiveMinutes = 300

    var id: Self { self }

    /// The choice a stored number of seconds shows as, by range as the Mac reads it.
    init(seconds: UInt32) {
        self = switch seconds {
        case ...20: .tenSeconds
        case ...45: .thirtySeconds
        case ...150: .oneMinute
        default: .fiveMinutes
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .tenSeconds: "10 seconds"
        case .thirtySeconds: "30 seconds"
        case .oneMinute: "1 minute"
        case .fiveMinutes: "5 minutes"
        }
    }
}

/// How long a sent message can still be taken back, as on the Mac: "5 seconds" keeps 6, so
/// the toast is up for five whole seconds.
nonisolated enum UndoSendDelay: UInt32, CaseIterable, Identifiable, Sendable {
    case off = 0
    case five = 6
    case ten = 10
    case twenty = 20
    case thirty = 30

    var id: Self { self }

    /// The nearest choice to a stored number of seconds.
    init(seconds: UInt32) {
        self = Self.allCases.min { abs(Int($0.rawValue) - Int(seconds)) < abs(Int($1.rawValue) - Int(seconds)) } ?? .five
    }

    var label: LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .five: "5 seconds"
        case .ten: "10 seconds"
        case .twenty: "20 seconds"
        case .thirty: "30 seconds"
        }
    }
}

nonisolated extension MarkReadChoice: @retroactive Identifiable, @retroactive CaseIterable {
    public var id: Self { self }
    public static var allCases: [MarkReadChoice] { [.open, .delay, .never] }

    var label: LocalizedStringResource {
        switch self {
        case .open: "When opened"
        case .delay: "After 2 seconds"
        case .never: "Manually"
        }
    }
}

/// Where a message's attachments are: under its text, or above it.
nonisolated enum AttachmentsPlace: CaseIterable, Identifiable, Sendable {
    case below, above

    var id: Self { self }

    var label: LocalizedStringResource {
        switch self {
        case .below: "Below message"
        case .above: "Above message"
        }
    }
}

nonisolated extension Preferences {
    var attachmentsPlace: AttachmentsPlace {
        get { attachmentsAbove ? .above : .below }
        set { attachmentsAbove = newValue == .above }
    }
}

nonisolated extension CategoryStyle: @retroactive Identifiable, @retroactive CaseIterable {
    public var id: Self { self }
    public static var allCases: [CategoryStyle] { [.off, .categories, .importantOther] }

    var label: LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .categories: "Categories"
        case .importantOther: "Important & Other"
        }
    }
}

/// The app's theme: the iPhone's, or always light or dark. Kept on this device.
nonisolated enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "Appearance"

    var label: LocalizedStringResource {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

nonisolated extension TextSize: @retroactive Identifiable, @retroactive CaseIterable {
    public var id: Self { self }
    public static var allCases: [TextSize] { [.small, .default, .large, .extraLarge] }

    var label: LocalizedStringResource {
        switch self {
        case .small: "Small"
        case .default: "Default"
        case .large: "Large"
        case .extraLarge: "Extra large"
        }
    }

    /// How much larger than the reading size mail text is drawn. The Mac draws mail at
    /// 13.5, 15, 17 and 19 points; iOS keeps those steps around its own reading size, which
    /// Dynamic Type sets.
    var scale: CGFloat {
        switch self {
        case .small: 13.5 / 15
        case .default: 1
        case .large: 17 / 15
        case .extraLarge: 19 / 15
        }
    }
}

/// Inbox type (Settings › Appearance), as on the Mac: the Inbox as it comes, or its starred
/// threads in a section of their own above the rest (in each account's inbox, its split
/// categories and All inboxes). Kept on this device.
nonisolated enum InboxType: String, CaseIterable, Identifiable, Sendable {
    case standard = "default"
    case starredFirst = "starred-first"

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "InboxType"

    var label: LocalizedStringResource {
        switch self {
        case .standard: "Default"
        case .starredFirst: "Starred first"
        }
    }
}

/// What Inbox zero shows over its sky (Settings › Appearance › Inbox Zero), as on the Mac:
/// the sun or the moon where the clock puts it, or the Classic "Inbox zero." headline in
/// the serif, with the line of the day in its italic. Kept on this device; a look this
/// version doesn't know reads as the sun and the moon.
nonisolated enum InboxZeroLook: String, CaseIterable, Identifiable, Sendable {
    case sunAndMoon = "daylight"
    case classic

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "InboxZeroLook"
    static let byDefault = InboxZeroLook.sunAndMoon

    var label: LocalizedStringResource {
        switch self {
        case .sunAndMoon: "Sun and moon"
        case .classic: "Classic"
        }
    }

    /// How much of the night shows: Classic keeps its whole starry sky; under the sun and
    /// the moon, the stars fade as the sun climbs (`Daylight.stars`).
    func starlight(_ body: Daylight.Body, height: Double) -> Double {
        switch self {
        case .sunAndMoon: Daylight.stars(body, height: height)
        case .classic: 1
        }
    }
}

/// The side of the phone's bar its round button is on (Settings › Appearance › Spaces
/// button), for the thumb that reaches it. A right-to-left language mirrors it with the rest
/// of the bar. Kept on this device.
nonisolated enum SpaceButtonSide: String, CaseIterable, Identifiable, Sendable {
    case left
    case right

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "SpaceButtonSide"
    static let byDefault = SpaceButtonSide.right

    var label: LocalizedStringResource {
        switch self {
        case .left: LocalizedStringResource("Left", comment: "Settings › Appearance › Spaces button: on the left of the bar.")
        case .right: LocalizedStringResource("Right", comment: "Settings › Appearance › Spaces button: on the right of the bar.")
        }
    }
}

/// The inboxes, or the user's own folders and labels too, as on the Mac: what the app
/// icon's number counts (`Preferences.badgeAllFolders`) and what new mail notifies
/// (`Preferences.notifyAllFolders`).
nonisolated enum FoldersChoice: CaseIterable, Identifiable, Sendable {
    case inbox
    case allFolders

    var id: Self { self }

    init(allFolders: Bool) {
        self = allFolders ? .allFolders : .inbox
    }

    var allFolders: Bool { self == .allFolders }

    var label: LocalizedStringResource {
        switch self {
        case .inbox: "Inbox"
        case .allFolders: "All folders"
        }
    }
}
