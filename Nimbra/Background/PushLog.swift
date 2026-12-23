import os

/// Diagnostics for push wake-ups, read from the device log (subsystem
/// `com.riangle.nimbra`, category `push`). Never an address, a hint, an id or a token:
/// only what happened.
nonisolated enum PushLog {
    static let logger = Logger(subsystem: "com.riangle.nimbra", category: "push")
}

extension MailError {
    /// The case's name only, for the log: never its message or the account.
    nonisolated var logKind: String {
        switch self {
        case .signedOut: "signedOut"
        case .needsAppPassword: "needsAppPassword"
        case .offline: "offline"
        case .notFound: "notFound"
        case .historyExpired: "historyExpired"
        case .needsFullAccess: "needsFullAccess"
        case .busy: "busy"
        case .keychain: "keychain"
        case .invalid: "invalid"
        case .failed: "failed"
        case .notConfigured: "notConfigured"
        case .needsConsent: "needsConsent"
        case .unsupported: "unsupported"
        case .unknownDevice: "unknownDevice"
        case .deviceRejected: "deviceRejected"
        case .certificateName: "certificateName"
        case .protection: "protection"
        case .keyImport: "keyImport"
        }
    }
}
