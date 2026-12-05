import Foundation
import NimbraCore

/// Send as: the other addresses an account sends from (08 · Settings · Addresses), typed
/// in for any account and listed by Gmail for a Gmail one, as on the Mac. The composer's
/// From picks one (`setFrom`); a reply starts from the one its message was sent to.
extension AppModel {
    /// Every address the user sends from, the accounts' own and their aliases: "Me" in the
    /// reader, the user's own card in Apple Contacts.
    var ownAddresses: [String] {
        accounts.flatMap(\.addresses)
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
        var changed = false
        for account in listing {
            let before = self.account(account)?.aliases ?? []
            guard let listed = await engine(for: account, work: { try $0.refreshAliases(accountId: account) }) else { continue }
            reached(account)
            if listed.map(Account.Alias.init) != before { changed = true }
        }
        if changed { await reloadAliases() }
    }

    /// The accounts' aliases as the engine keeps them now, in place, without listing their
    /// mailboxes again.
    func reloadAliases() async {
        guard let list = await engine(work: { $0.accounts() }) else { return }
        let aliases = Dictionary(list.map { ($0.id, $0.aliases.map(Account.Alias.init)) }, uniquingKeysWith: { first, _ in first })
        for index in accounts.indices {
            if let kept = aliases[accounts[index].id], kept != accounts[index].aliases {
                accounts[index].aliases = kept
            }
        }
    }
}
