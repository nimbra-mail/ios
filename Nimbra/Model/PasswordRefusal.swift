import Foundation

/// A password the server did not take, as IMAP setup and Sign in again show it: what to do,
/// and, when only an app password will do, the help page on making one.
nonisolated struct PasswordRefusal: Equatable, Sendable {
    let message: String
    var help: URL?

    init(_ message: String, help: URL? = nil) {
        self.message = message
        self.help = help
    }

    init(_ error: MailError) {
        self.init(ImapSetup.message(error), help: error.appPasswordHelp)
    }

    /// An API token a JMAP server did not take: the engine's reason when it gives one.
    init(token error: MailError) {
        self.init(ImapSetup.tokenMessage(error))
    }
}
