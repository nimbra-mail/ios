import SwiftUI

/// The list's look (Settings › Appearance), as on the Mac's `ListLook`: each row of a list
/// of several accounts marked with its account's colour. Off at first, so the calm list
/// stays the default. Kept on this device.
nonisolated enum ListLook {
    /// The `@AppStorage` key: a bar in its account's colour at the left of each row of a
    /// list of several accounts (All inboxes, Mailboxes › Every account).
    static let accountColorsKey = "AccountColors"
    /// Account colours start off.
    static let accountColorsByDefault = false
}

extension EnvironmentValues {
    /// The rows listed are of several accounts (All inboxes, an every-account mailbox):
    /// with account colours on, each is marked with its account's.
    @Entry var listsEveryAccount = false
}
