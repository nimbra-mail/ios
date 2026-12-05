import NimbraCore
import SwiftUI

extension Account {
    /// Who signs it in again: Google or Microsoft (an account with its own servers takes
    /// its password again in its setup instead, and a JMAP account a new API token).
    var provider: OAuthProvider? {
        switch kind {
        case .gmail: .google
        case .microsoft: .microsoft
        case .imap, .jmap: nil
        }
    }

    /// What the account is, after its address ("team@doccupine.com · Fastmail").
    var providerLabel: LocalizedStringResource {
        isFastmail ? "Fastmail" : kind.label
    }
}

extension Account.Kind {
    /// What the account is, after its address ("luan@riangle.com · Gmail").
    var label: LocalizedStringResource {
        switch self {
        case .gmail: "Gmail"
        case .microsoft: "Microsoft"
        case .imap: "IMAP"
        case .jmap: "JMAP"
        }
    }
}

extension SignatureInfo {
    /// Its name, or "Untitled" for one without.
    var displayName: Text {
        let name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? Text("Untitled") : Text(verbatim: name)
    }
}
