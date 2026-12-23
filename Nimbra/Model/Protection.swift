import Foundation
import NimbraCore

// What a message being written asks for, signed or encrypted. A message goes out as it asks
// or not at all: only what the person taps in Compose's menu, or Send unencrypted on the card
// that says why it cannot be, asks for less.

nonisolated extension AccountSecurity {
    /// Whether the account has what `scheme` signs and decrypts with.
    func holds(_ scheme: SecurityScheme) -> Bool {
        switch scheme {
        case .openPgp: hasOpenpgpKey
        case .smime: hasSmimeCertificate
        }
    }
}

nonisolated extension MessageProtection {
    /// The protection, or nil when it asks for nothing.
    var orNone: MessageProtection? { sign || encrypt ? self : nil }

    /// What a message asks for once it is sent from an account with `security`: what it asked
    /// before (`asked`) and what the account's new messages ask, together, so changing From
    /// never takes protection away. In the standard it was in while the account has that, else
    /// in the account's; an account with neither keeps what was asked, which stops Send until
    /// the person decides.
    static func joined(_ asked: MessageProtection?, _ security: AccountSecurity) -> MessageProtection? {
        let defaults = security.protection
        let kept = asked.flatMap { security.holds($0.scheme) ? $0.scheme : nil }
        let scheme = kept ?? security.scheme ?? asked?.scheme ?? defaults.scheme
        return MessageProtection(
            sign: asked?.sign == true || defaults.sign,
            encrypt: asked?.encrypt == true || defaults.encrypt,
            scheme: scheme
        ).orNone
    }

    /// What an answer to a conversation asks for from the start: encryption when the message it
    /// answers came encrypted (its text is quoted in the answer), in that message's standard.
    /// The account's defaults come on top.
    static func answering(_ messages: [MailMessage]) -> MessageProtection? {
        // The latest, and under a draft or one in Trash the one it answers.
        let answered = [messages.last, messages.last { !$0.draft }, messages.last { !$0.draft && $0.bin == nil }]
        for message in answered {
            guard let security = message?.security, security.encryption != .none else { continue }
            return MessageProtection(sign: false, encrypt: true, scheme: security.scheme)
        }
        return nil
    }
}

/// What decides whether a message can be protected as it asks: once any of it changes, a
/// `ProtectionBlock` raised before says nothing any more.
nonisolated struct ProtectionAbout: Hashable, Sendable {
    let from: Account.ID
    let alias: String?
    let recipients: [String]
    let protection: MessageProtection?
}

/// What the person said this one sending may go without ("Send unencrypted", "Send unsigned"),
/// for exactly this message: any edit to it, and it no longer counts. Never kept in the
/// message: Undo, a refusal and the next Send ask for everything again.
nonisolated struct SendWithout: Hashable, Sendable {
    let account: Account.ID
    /// The message as it was when the person tapped, with all the protection it asks for.
    let message: OutgoingMessage
    let encryption: Bool
    let signature: Bool

    /// Whether it was said of this very message.
    func covers(_ message: OutgoingMessage, from account: Account.ID) -> Bool {
        self.account == account && self.message == message
    }

    /// What is left of `asked`.
    func of(_ asked: MessageProtection?) -> MessageProtection? {
        guard var left = asked else { return nil }
        if signature { left.sign = false }
        if encryption { left.encrypt = false }
        return left.orNone
    }
}

/// Why a message was not sent as it asks, shown on a card in Compose until the person decides.
nonisolated struct ProtectionBlock: Hashable, Sendable {
    /// Looking for the keys that are missing (OpenPGP).
    nonisolated enum Step: Hashable, Sendable {
        case ask
        /// In the recipients' own domains.
        case finding
        case noneOnDomain
        /// On keys.openpgp.org, once the person asked.
        case searching
        case noneOnServer
        /// Neither found nor known not to be there: `why`.
        case failed(why: String, onServer: Bool)
    }

    /// One block, or one search in it: another one, or none, means nobody waits for this one.
    var id = UUID()
    var problem: ProtectionProblem
    let about: ProtectionAbout
    /// When it was to be sent (Send later); nil for Send.
    let sendAt: Date?
    /// What it was already allowed to go without.
    var without: SendWithout?
    var step: Step = .ask

    /// The message still asks to be encrypted: Send unencrypted is what the card offers, else
    /// Send unsigned.
    var isEncrypting: Bool {
        let asked = without.map { $0.of(about.protection) } ?? about.protection
        return asked?.encrypt == true
    }

    /// Whose keys are missing.
    var missing: [String] {
        if case .missingKeys(_, let addresses) = problem { return addresses }
        return []
    }

    var scheme: SecurityScheme { problem.scheme }

    /// Whether keys can be looked for: OpenPGP's. S/MIME certificates come with signed mail.
    var canFind: Bool { !missing.isEmpty && scheme == .openPgp }

    /// Where the button looks next: keys.openpgp.org only once their own domains have none.
    var asksServer: Bool {
        switch step {
        case .noneOnDomain, .searching, .noneOnServer: true
        case .failed(_, let onServer): onServer
        case .ask, .finding: false
        }
    }

    var isLooking: Bool { step == .finding || step == .searching }
}

nonisolated extension ProtectionProblem {
    /// The standard it is about.
    var scheme: SecurityScheme {
        switch self {
        case .missingKeys(let scheme, _), .noKey(let scheme), .notForAddress(let scheme, _), .expired(let scheme): scheme
        }
    }
}
