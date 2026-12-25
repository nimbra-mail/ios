import Foundation
import NimbraCore

/// How a seal reads at a glance (the kit's iOS/Seal): only `verified` says the sender is who
/// they say. `accent` is what a message being written asks for.
nonisolated enum SealTone: Hashable, Sendable {
    case verified, encrypted, warning, danger, accent, neutral
}

/// What a message's protection came to, as its seal says it.
nonisolated enum Seal: Hashable, Sendable, CaseIterable {
    case signed
    case signedAndEncrypted
    case encrypted
    /// OpenPGP: the signature is right, and nobody compared the key.
    case keyNotVerified
    /// S/MIME: the certificate comes from an authority this iPhone does not trust.
    case notVerified
    case signerMismatch
    case invalid
    case locked

    var tone: SealTone {
        switch self {
        case .signed, .signedAndEncrypted: .verified
        case .encrypted: .encrypted
        case .keyNotVerified, .notVerified, .signerMismatch: .warning
        case .invalid, .locked: .danger
        }
    }

    var title: String {
        switch self {
        case .signed: String(localized: "Signed")
        case .signedAndEncrypted: String(localized: "Signed and encrypted")
        case .encrypted: String(localized: "Encrypted")
        case .keyNotVerified: String(localized: "Signed, key not verified")
        case .notVerified: String(localized: "Signature not verified")
        case .signerMismatch: String(localized: "Signer doesn’t match")
        case .invalid: String(localized: "Signature invalid")
        case .locked: String(localized: "Can’t decrypt")
        }
    }

    /// The sentence that explains it, in the message's standard.
    func detail(_ scheme: SecurityScheme) -> String {
        switch (self, scheme) {
        case (.signed, .openPgp), (.signedAndEncrypted, .openPgp):
            String(localized: "The signature is valid and you verified this OpenPGP key. The message hasn’t changed since it was signed.")
        case (.signed, .smime), (.signedAndEncrypted, .smime):
            String(localized: "The signature is valid and its certificate is trusted. The message hasn’t changed since it was signed.")
        case (.encrypted, _):
            String(localized: "This message was encrypted for you, and decrypted on this iPhone.")
        case (.keyNotVerified, _):
            String(localized: "The signature is valid. To be sure the key is the sender’s, compare its fingerprint with them, then mark it verified in Settings.")
        case (.notVerified, _):
            String(localized: "The signature is valid, but its certificate comes from an authority this iPhone doesn’t trust.")
        case (.signerMismatch, .openPgp):
            String(localized: "The signature is valid, but its OpenPGP key is for another address than the sender’s.")
        case (.signerMismatch, .smime):
            String(localized: "The signature is valid, but its certificate is for another address than the sender’s.")
        case (.invalid, _):
            String(localized: "The message changed after it was signed, or the signature is damaged.")
        case (.locked, .openPgp):
            String(localized: "This message is encrypted with OpenPGP. Add your OpenPGP key in Settings to read it.")
        case (.locked, .smime):
            String(localized: "This message is encrypted for a certificate that isn’t on this iPhone. Import it in Settings to read it.")
        }
    }
}

nonisolated extension MessageSecurity {
    /// The seals of a message, the signature's first. A signature reads as trusted only when
    /// the engine trusts it, says whose it is, and their key is not one that changed since:
    /// anything short of that is a warning, with the encryption in a seal of its own.
    var seals: [Seal] {
        if encryption == .locked { return [.locked] }
        let decrypted = encryption == .decrypted
        guard let signature else { return decrypted ? [.encrypted] : [] }
        let untrusted: Seal = scheme == .openPgp ? .keyNotVerified : .notVerified
        let seal: Seal
        switch signature.verdict {
        case .trusted:
            if !signerKeyChanged, signature.signer != nil { return [decrypted ? .signedAndEncrypted : .signed] }
            seal = untrusted
        case .untrusted: seal = untrusted
        case .mismatch: seal = .signerMismatch
        case .invalid: seal = .invalid
        }
        return decrypted ? [seal, .encrypted] : [seal]
    }
}

nonisolated extension Message {
    /// It came encrypted and nothing here opens it: there is nothing of it to show.
    var isLocked: Bool { security?.encryption == .locked }

    /// S/MIME decrypted it, and its encryption does not show that it was changed on the way:
    /// an image put around the secret text would send it to whoever changed it (EFAIL).
    /// OpenPGP mail that was changed is never decrypted.
    var isChangeable: Bool { security?.scheme == .smime && security?.encryption == .decrypted }

    /// It came encrypted, opened here or not: what it says and its files stay off the disk and
    /// out of notifications.
    var isSealed: Bool { protectedSubject != nil || (security.map { $0.encryption != .none } ?? false) }
}

nonisolated extension MailThread {
    /// The Subject to show of a conversation: the newest its messages' encryption hid, else
    /// what the list says.
    static func protectedSubject(_ messages: [Message], listed: String) -> String {
        messages.last { !($0.protectedSubject ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?.protectedSubject ?? listed
    }
}

nonisolated extension NimbraCore.MailThread {
    /// Any of its messages came encrypted, opened here or not.
    var isSealed: Bool {
        messages.contains { message in
            message.protectedSubject != nil || (message.security.map { $0.encryption != .none } ?? false)
        }
    }
}
