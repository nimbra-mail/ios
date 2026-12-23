import Foundation
import NimbraCore
import SwiftUI

/// A signed-in mailbox on this device: the engine's account.
nonisolated struct Account: Identifiable, Hashable, Sendable {
    /// What kind of servers it signs in to.
    nonisolated enum Kind: Hashable, Sendable {
        /// Gmail or Google Workspace: Google's sign-in, and Gmail's categories.
        case gmail
        /// Outlook.com or Microsoft 365: Microsoft's sign-in.
        case microsoft
        /// Its own IMAP and SMTP servers, with a password.
        case imap
        /// A JMAP server (Fastmail's, say), with an API token.
        case jmap

        /// It has labels (a thread wears several), not folders: Gmail and JMAP. IMAP and
        /// Microsoft accounts have folders, as the Mac calls them.
        var hasLabels: Bool {
            switch self {
            case .gmail, .jmap: true
            case .microsoft, .imap: false
            }
        }
    }

    /// The engine's id for it.
    let id: String
    let email: String
    let kind: Kind
    /// A JMAP account on Fastmail's own server (its own domains, or a domain whose mail
    /// Fastmail runs), as the engine says. False for every other kind.
    var isFastmail: Bool
    /// New messages are from it unless another is picked.
    var isDefault: Bool
    /// The other addresses it sends from, in the order they are offered: typed in Settings
    /// or, for Gmail, its verified "Send mail as" ones. Never its own address.
    var aliases: [Alias]
    /// Where replies to mail from its own address go, as Gmail says; empty for none.
    var replyTo: String
    /// Gmail keeps a signature for its own address that is not one of the account's yet.
    var gmailSignature: Bool
    /// What the user calls it ("Work"), shown in place of its domain where accounts are
    /// listed; empty for none. Never sent.
    var nickname: String
    /// Its colour (`#rrggbb`, one of `colorPalette()`), which tints what is selected while
    /// it is shown; nil for the app's own.
    var color: String?
    /// The id of the Space it is in (`AppModel.spaces`); empty without Spaces.
    var space: String

    /// Turned off (`AppModel+AccountOff`): not checked and left out of every list of mail,
    /// with its sign-in and mail still on this iPhone. Only Settings lists it.
    var isOff: Bool
    /// Its new mail and snoozes do not notify (`AppModel.setNotifies`).
    var isMuted: Bool
    /// Addresses put in the Bcc of every message it sends, in order.
    var alwaysBcc: [String]
    /// The Microsoft 365 shared mailboxes it opens, by address, in the order added.
    var sharedMailboxes: [String]

    /// Another address the account sends from: mail from it carries it (and its name) in
    /// From, and goes out through the account.
    nonisolated struct Alias: Hashable, Sendable {
        let address: String
        /// The name it is sent with; empty for none.
        let name: String
        /// Listed by Gmail, rather than typed in: it is removed in Gmail's settings.
        let fromGmail: Bool
        /// One of a JMAP account's identities, rather than typed in: it is made or removed
        /// at the provider.
        let fromServer: Bool
        /// The SMTP server Gmail sends it through ("smtp.example.com"); empty when Gmail
        /// sends it itself.
        var relay: String = ""
        /// Where replies to its mail go, as Gmail says; empty for none.
        var replyTo: String = ""
        /// Gmail's default address: new messages start from it.
        var gmailDefault = false
        /// Gmail keeps a signature for it that is not one of the account's yet.
        var gmailSignature = false
        /// Gmail sends it itself from another domain: some recipients may treat it as spam.
        var unaligned = false

        init(address: String, name: String = "", fromGmail: Bool = false, fromServer: Bool = false) {
            self.address = address
            self.name = name
            self.fromGmail = fromGmail
            self.fromServer = fromServer
        }

        init(_ alias: NimbraCore.Alias) {
            self.init(address: alias.address, name: alias.name, fromGmail: alias.fromGmail, fromServer: alias.fromServer)
            relay = alias.relay
            replyTo = alias.replyTo
            gmailDefault = alias.gmailDefault
            gmailSignature = alias.gmailSignature
            unaligned = alias.unaligned
        }

        /// Listed by the provider (Gmail or a JMAP server): removed there, not here.
        var isListed: Bool { fromGmail || fromServer }
    }

    init(
        id: String, email: String, kind: Kind, isDefault: Bool = false, aliases: [Alias] = [], isFastmail: Bool = false,
        replyTo: String = "", gmailSignature: Bool = false, nickname: String = "", color: String? = nil, space: String = "",
        isOff: Bool = false, isMuted: Bool = false, alwaysBcc: [String] = [], sharedMailboxes: [String] = []
    ) {
        self.id = id
        self.email = email
        self.kind = kind
        self.isFastmail = kind == .jmap && isFastmail
        self.isDefault = isDefault
        self.aliases = aliases
        self.replyTo = replyTo
        self.gmailSignature = gmailSignature
        self.nickname = nickname
        self.color = color
        self.space = space
        self.isOff = isOff
        self.isMuted = isMuted
        self.alwaysBcc = alwaysBcc
        self.sharedMailboxes = sharedMailboxes
    }

    init(_ account: NimbraCore.Account) {
        let kind: Kind = switch account.kind {
        case .gmail: .gmail
        case .microsoft: .microsoft
        case .imap: .imap
        case .jmap: .jmap
        }
        self.init(
            id: account.id, email: account.email, kind: kind, isDefault: account.isDefault,
            aliases: account.aliases.map(Alias.init), isFastmail: account.fastmail,
            replyTo: account.replyTo, gmailSignature: account.gmailSignature,
            nickname: account.nickname, color: account.color, space: account.space,
            isOff: account.off, isMuted: account.muted, alwaysBcc: account.alwaysBcc, sharedMailboxes: account.sharedMailboxes
        )
    }

    /// The alias new messages start from: Gmail's default address, when it is an alias.
    /// Nil for the account's own.
    var newMessageAlias: Alias? { aliases.first(where: \.gmailDefault) }

    /// Every address it sends from: its own first, then its aliases.
    var addresses: [String] { [email] + aliases.map(\.address) }

    /// The alias with this address (any case); nil for the account's own and for others.
    func alias(_ address: String?) -> Alias? {
        guard let address else { return nil }
        return aliases.first { $0.address.caseInsensitiveCompare(address) == .orderedSame }
    }

    /// What the account is called in a list: its nickname ("Work"), else its address's
    /// domain ("riangle.com").
    var name: String {
        nickname.isEmpty ? domain : nickname
    }

    /// Its address's domain ("riangle.com").
    var domain: String {
        email.split(separator: "@").last.map(String.init) ?? email
    }

    /// Its colour, for what is selected while it is shown; nil for the accent.
    var tint: Color? { Color(engineHex: color) }

    /// Who it belongs to, for the avatar: the address before the @, with its own tone.
    var person: Person {
        let local = email.split(separator: "@").first.map(String.init) ?? email
        let words = local.split(whereSeparator: { ".-_".contains($0) }).map(\.capitalized)
        return Person(name: words.joined(separator: " "), email: email, tone: .for(email))
    }
}
