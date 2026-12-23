import Foundation
import NimbraCore

/// Send as: the other addresses an account sends from (08 · Settings · Addresses), typed
/// in for any account and listed by Gmail for a Gmail one, as on the Mac. The composer's
/// From picks one (`setFrom`); a reply starts from the one its message was sent to.
extension AppModel {
    /// Every address the user sends from, the accounts' own and their aliases: "Me" in the
    /// reader, the user's own card in Apple Contacts.
    var ownAddresses: [String] {
        allAccounts.flatMap(\.addresses)
    }

    /// Whether the address is one the user sends from (any case).
    func isOwnAddress(_ address: String) -> Bool {
        ownAddresses.contains { $0.caseInsensitiveCompare(address) == .orderedSame }
    }

    /// How adding an alias went.
    nonisolated enum AliasAdding: Equatable, Sendable {
        case added
        /// The engine refused it, with the words to show under the field: not an address,
        /// the account's own, already there.
        case refused(String)
        /// Something else went wrong; an alert says what.
        case failed
    }

    /// Adds an address the account sends from, with the name it is sent with.
    func addAlias(_ address: String, name: String, to account: Account.ID) async -> AliasAdding {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let host else { return .failed }
        do throws(MailError) {
            try await host.call { try $0.addAlias(accountId: account, address: address, name: name) }
        } catch {
            if case .invalid(let message) = error { return .refused(message) }
            handle(error, account: account, report: true)
            return .failed
        }
        await reloadAliases()
        return .added
    }

    /// Takes a typed alias off the account. A composer from it goes back to the account's
    /// own address.
    func removeAlias(_ address: String, from account: Account.ID) async {
        let done: Void? = await engine(for: account, report: true) {
            try $0.removeAlias(accountId: account, address: address)
        }
        guard done != nil else { return }
        await reloadAliases()
        if let composer, composer.from == account,
           composer.alias?.address.caseInsensitiveCompare(address) == .orderedSame {
            composer.alias = nil
            composerChanged(composer)
        }
    }

    /// Asks the providers that list them for the addresses an account sends from: Gmail's
    /// "Send mail as" addresses and a JMAP account's identities, at launch and when Settings
    /// or From shows them. Network; quiet when it fails.
    func refreshListedAliases() async {
        let listing = accounts.filter { $0.kind == .gmail || $0.kind == .jmap }.map(\.id)
        guard !listing.isEmpty else { return }
        var reachedAny = false
        for account in listing {
            guard await engine(for: account, work: { try $0.refreshAliases(accountId: account) }) != nil else { continue }
            reached(account)
            reachedAny = true
        }
        // Gmail's reply-to and signature for the account's own address come with the
        // listing too, so it is read again even when no alias changed.
        if reachedAny { await reloadAliases() }
    }

    /// The accounts' aliases as the engine keeps them now, in place, without listing their
    /// mailboxes again.
    func reloadAliases() async {
        guard let list = await engine(work: { $0.accounts() }) else { return }
        let kept = Dictionary(list.map { ($0.id, Account($0)) }, uniquingKeysWith: { first, _ in first })
        for index in allAccounts.indices {
            guard let account = kept[allAccounts[index].id] else { continue }
            if account.aliases != allAccounts[index].aliases { allAccounts[index].aliases = account.aliases }
            if account.replyTo != allAccounts[index].replyTo { allAccounts[index].replyTo = account.replyTo }
            if account.gmailSignature != allAccounts[index].gmailSignature { allAccounts[index].gmailSignature = account.gmailSignature }
            if account.alwaysBcc != allAccounts[index].alwaysBcc { allAccounts[index].alwaysBcc = account.alwaysBcc }
            if account.sharedMailboxes != allAccounts[index].sharedMailboxes { allAccounts[index].sharedMailboxes = account.sharedMailboxes }
        }
    }
}

// MARK: An address's signature

/// What mail from an address starts with (08 · Settings · Address › Signature).
nonisolated enum AddressSignature: Hashable, Sendable {
    /// The account's default (an alias only).
    case accountDefault
    case none
    case signature(String)

    init(_ choice: AliasSignatureChoice) {
        if choice.followsAccount {
            self = .accountDefault
        } else {
            self = choice.signatureId.map(Self.signature) ?? .none
        }
    }
}

extension AppModel {
    /// What the address starts with: for an alias its own choice, for the account's own
    /// address the account's default (nil: Settings has not read the signatures yet).
    func addressSignature(_ address: String, in account: Account) async -> AddressSignature? {
        if account.alias(address) == nil {
            guard let list = signatures[account.id] else { return nil }
            return list.first(where: \.isDefault).map { .signature($0.id) } ?? AddressSignature.none
        }
        let id = account.id
        return await engine(for: id) { $0.aliasSignature(accountId: id, address: address) }.map(AddressSignature.init)
    }

    /// Chooses what mail from the address starts with. For the account's own address it
    /// is the account's default. Whether it was kept; a failure is in `alert`.
    @discardableResult
    func setAddressSignature(_ choice: AddressSignature, for address: String, in account: Account) async -> Bool {
        let id = account.id
        let done: Void?
        if account.alias(address) == nil {
            let signature: String? = if case .signature(let chosen) = choice { chosen } else { nil }
            done = await engine(for: id, report: true) { try $0.setDefaultSignature(accountId: id, signatureId: signature) }
            await loadSignatures(id)
        } else {
            let (follows, signature): (Bool, String?) = switch choice {
            case .accountDefault: (true, nil)
            case .none: (false, nil)
            case .signature(let chosen): (false, chosen)
            }
            done = await engine(for: id, report: true) {
                try $0.setAliasSignature(accountId: id, address: address, followAccount: follows, signatureId: signature)
            }
        }
        return done != nil
    }

    /// Makes the signature Gmail keeps for the address one of the account's, and what
    /// mail from the address starts with. Whether it was taken; a failure is in `alert`.
    @discardableResult
    func importGmailSignature(for address: String, in account: Account.ID) async -> Bool {
        let taken = await engine(for: account, report: true) { try $0.importGmailSignature(accountId: account, address: address) }
        await loadSignatures(account)
        await reloadAliases()
        return taken != nil
    }
}
