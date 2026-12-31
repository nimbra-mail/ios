import SwiftUI

/// The list's look (Settings › Appearance): each row of a list of several accounts says
/// which account it is of. Kept on this device.
nonisolated enum ListLook {
    /// The `@AppStorage` key: a line with the account's colour and name over each row of a
    /// list of several accounts (All inboxes, Mailboxes › Every account, Search).
    static let accountNamesKey = "AccountNames"
    /// Account names start on: a mixed list has nothing else to tell its accounts apart.
    static let accountNamesByDefault = true
}

extension EnvironmentValues {
    /// The rows listed are of several accounts (All inboxes, an every-account mailbox): each
    /// names its own, unless account names are off.
    @Entry var listsEveryAccount = false
}
