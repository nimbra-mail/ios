import Foundation

/// The App Group the app and its Notification Service Extension share
/// (`com.apple.security.application-groups` in both targets' entitlements). It holds no
/// mail: the notification ledger (account and thread ids with a time) and the lock the
/// extension takes while it reads new mail.
nonisolated enum AppGroup {
    static let id = "group.com.riangle.nimbra"

    /// The group's defaults; the process's own when the group is not there (a build
    /// without the entitlement), so nothing crashes.
    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    /// The group's folder, nil without the entitlement.
    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}
