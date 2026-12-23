import Foundation
import NimbraCore

/// What went wrong, in the states the app shows: the engine's `NimbraError`, and what only
/// the app knows (a sign-in that is not set up in this build).
nonisolated enum MailError: Error, Equatable, Sendable {
    /// The account's sign-in is gone (revoked, expired, a password changed): sign in again.
    /// Nil when it is the address being added that did not take the password or sign-in.
    case signedOut(accountID: String?)
    /// As `signedOut`, for a password the provider takes only as an app password: a Google
    /// account's own password once 2-Step Verification is on, and Yahoo's and AOL's always.
    case needsAppPassword(accountID: String?, provider: AppPasswordProvider)
    /// No connection to the server.
    case offline
    /// The thread, message, draft or label is gone.
    case notFound
    /// The change feed is too old: the mailbox is listed afresh.
    case historyExpired
    /// Deleting for good needs one more permission from Google.
    case needsFullAccess
    /// The mail service asked to slow down (Gmail's rate limit). Nothing was changed: the
    /// same call is tried again a little later (`AppModel.engine`).
    case busy
    /// The Keychain could not be read (the device is still locked after a restart, most
    /// likely). Never "signed out".
    case keychain
    /// What was asked is not valid. The engine's words, made to be shown.
    case invalid(String)
    /// Anything else. The engine's words, made to be shown.
    case failed(String)
    /// This build has no client id for the provider (`Config/OAuth.xcconfig`).
    case notConfigured(OAuthProvider)
    /// Push needs one more permission from the account's sign-in (made before Nimbra asked
    /// for push): sign in again. The account itself still works.
    case needsConsent(accountID: String?)
    /// This kind of account cannot do it (push for an account with its own servers).
    case unsupported
    /// The push server does not know this device: register it again.
    case unknownDevice
    /// The push server refused this device's key: make a new device id and secret.
    case deviceRejected
    /// Setting up an account with its own servers: the incoming (or outgoing) server
    /// `host` showed a certificate that checks out for other `names`. Nothing was sent to
    /// it. `suggested` is the name to offer (its server answers with its certificate
    /// checked), nil when none does: with a yes, it goes in that server's host and the
    /// same call is made again.
    case certificateName(incoming: Bool, host: String, names: [String], suggested: String?)
    /// The message cannot be signed or encrypted as it asks: a key or certificate is missing
    /// or has expired. Nothing was sent or saved.
    case protection(ProtectionProblem)
    /// An OpenPGP key or S/MIME certificate was not imported.
    case keyImport(KeyImportProblem)

    /// Maps what an engine call threw. Engine messages never carry a secret.
    init(_ error: any Error) {
        switch error {
        case let error as MailError:
            self = error
        case let error as NimbraError:
            switch error {
            case .SignedOut(let accountId): self = .signedOut(accountID: accountId)
            case .NeedsAppPassword(let accountId, let provider): self = .needsAppPassword(accountID: accountId, provider: provider)
            case .Offline: self = .offline
            case .NotFound: self = .notFound
            case .HistoryExpired: self = .historyExpired
            case .NeedsFullAccess: self = .needsFullAccess
            case .Busy: self = .busy
            case .Keychain: self = .keychain
            case .Invalid(let message): self = .invalid(message)
            case .Failed(let message): self = .failed(message)
            case .NeedsConsent(let accountId): self = .needsConsent(accountID: accountId)
            case .Unsupported: self = .unsupported
            case .UnknownDevice: self = .unknownDevice
            case .DeviceRejected: self = .deviceRejected
            case .CertificateName(let incoming, let host, let names, let suggested):
                self = .certificateName(incoming: incoming, host: host, names: names, suggested: suggested)
            case .Protection(let problem): self = .protection(problem)
            case .KeyImport(let problem): self = .keyImport(problem)
            }
        default:
            self = .failed(String(localized: "Something went wrong. Try again."))
        }
    }

    /// A certificate for other names, as the Mac says it: with a name to use, the offer
    /// (`suggested` is the name its button puts in); else the names it is for.
    nonisolated static func certificateMessage(incoming: Bool, host: String, names: [String], suggested: String?) -> String {
        switch (suggested, incoming) {
        case (let name?, true):
            String(localized: "The incoming (IMAP) server’s certificate is for another name: \(name). Nimbra can use that name, and checks the certificate as usual.")
        case (let name?, false):
            String(localized: "The outgoing (SMTP) server’s certificate is for another name: \(name). Nimbra can use that name, and checks the certificate as usual.")
        case (nil, _):
            certificateNames(host: host, names: names)
        }
    }

    /// Why a message cannot be signed or encrypted, with who it is about.
    nonisolated static func protectionMessage(_ problem: ProtectionProblem) -> String {
        switch problem {
        case .missingKeys(let scheme, let addresses):
            let list = addresses.formatted(.list(type: .and))
            // One or several of them: the languages' own forms, and the count is not said.
            switch (scheme, addresses.count == 1) {
            case (.openPgp, true): return String(localized: "Can’t encrypt for \(list): there is no OpenPGP key for them yet.")
            case (.openPgp, false): return String(localized: "Can’t encrypt for \(list): there are no OpenPGP keys for them yet.")
            case (.smime, true): return String(localized: "Can’t encrypt for \(list): there is no certificate for them yet. A signed message from them brings one.")
            case (.smime, false): return String(localized: "Can’t encrypt for \(list): there are no certificates for them yet. A signed message from each brings one.")
            }
        case .noKey(.openPgp):
            return String(localized: "This message asks to be signed or encrypted, but this account has no OpenPGP key on this iPhone. Turn both off, or add a key in Settings.")
        case .noKey(.smime):
            return String(localized: "This message asks to be signed or encrypted, but this account has no certificate on this iPhone. Turn both off, or import the certificate in Settings.")
        case .notForAddress(_, let address):
            return String(localized: "The key or certificate on this iPhone is not for \(address), so the message was not sent.")
        case .expired(.openPgp):
            return String(localized: "This key has expired, was revoked, or can’t be used.")
        case .expired(.smime):
            return String(localized: "This certificate has expired.")
        }
    }

    /// Why a key or a certificate was not taken, and what to do.
    nonisolated static func keyImportMessage(_ problem: KeyImportProblem, _ scheme: SecurityScheme) -> String {
        switch scheme {
        case .openPgp:
            switch problem {
            case .needsPassphrase: String(localized: "This key is protected with a passphrase. Nimbra asks for it once and keeps the key in the Keychain, never the file or its passphrase.")
            case .wrongPassphrase: String(localized: "That passphrase doesn’t unlock the key.")
            case .unreadable: String(localized: "That file isn’t an OpenPGP key.")
            case .noSecretKey: String(localized: "That’s a public key. Import the secret key to sign and read encrypted mail.")
            case .notForAddress: String(localized: "This key is for another address than this account’s.")
            case .unusable, .notForMail, .expired: String(localized: "This key has expired, was revoked, or can’t be used.")
            }
        case .smime:
            switch problem {
            case .needsPassphrase, .wrongPassphrase: String(localized: "That password doesn’t open the file.")
            case .unreadable: String(localized: "That file couldn’t be read.")
            case .noSecretKey: String(localized: "The file has a certificate but no private key. Export it again with its key.")
            case .notForAddress: String(localized: "This certificate is for another address than this account’s.")
            case .unusable, .notForMail: String(localized: "This certificate isn’t for signing or encrypting mail.")
            case .expired: String(localized: "This certificate has expired.")
            }
        }
    }

    /// Which names a server's certificate is for, with no name to offer.
    nonisolated static func certificateNames(host: String, names: [String]) -> String {
        let list = names.formatted(.list(type: .and))
        return String(localized: "\(host)’s certificate is for \(list), so Nimbra did not connect.")
    }

    /// Where making an app password is explained, for the provider that asked for one.
    var appPasswordHelp: URL? {
        guard case .needsAppPassword(_, let provider) = self else { return nil }
        return provider.helpURL
    }

    /// One or two sentences for an alert or a notice row.
    var message: String {
        switch self {
        case .signedOut, .needsAppPassword:
            String(localized: "This account was signed out. Sign in again to keep getting mail.")
        case .offline:
            String(localized: "You’re offline. Nimbra shows what is on this iPhone and catches up when you’re back.")
        case .notFound:
            String(localized: "It is not there any more.")
        case .historyExpired:
            String(localized: "The mailbox is being listed again.")
        case .needsFullAccess:
            String(localized: "Deleting for good needs one more permission from Google.")
        case .busy:
            String(localized: "Your mail service is busy right now. Try again in a minute.")
        case .keychain:
            String(localized: "Nimbra could not read its Keychain. Unlock your iPhone and try again.")
        case .invalid(let message), .failed(let message):
            message
        case .protection(let problem):
            Self.protectionMessage(problem)
        case .keyImport(let problem):
            Self.keyImportMessage(problem, .openPgp)
        case .needsConsent:
            String(localized: "Sign in to this account again to get its new mail the moment it arrives.")
        case .unsupported:
            String(localized: "This account can’t do that.")
        case .unknownDevice, .deviceRejected:
            String(localized: "Something went wrong. Try again.")
        case .certificateName(let incoming, let host, let names, let suggested):
            Self.certificateMessage(incoming: incoming, host: host, names: names, suggested: suggested)
        case .notConfigured(let provider):
            switch provider {
            case .google: String(localized: "Sign-in with Google isn’t set up in this build of Nimbra.")
            case .microsoft: String(localized: "Sign-in with Microsoft isn’t set up in this build of Nimbra.")
            }
        }
    }
}
