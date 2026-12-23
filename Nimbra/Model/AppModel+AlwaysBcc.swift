import Foundation
import NimbraCore

/// Always Bcc (Settings › an account): addresses that get a copy of everything the account
/// sends. The composer puts them in Bcc, where they show and can be removed for one message
/// (`Composer.applyAlwaysBcc`); the engine only keeps the list.
extension AppModel {
    /// Adds the addresses typed (several with commas) to the account's. Disk.
    func addAlwaysBcc(_ typed: String, to id: Account.ID) async -> AliasAdding {
        let found = typed.split(whereSeparator: { ",;\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !found.isEmpty, let account = account(id) else { return .failed }
        guard found.allSatisfy({ isEmailAddress(text: $0) }) else { return .refused(Self.notAnAddress) }
        return await keepAlwaysBcc(account.alwaysBcc + found, of: id) ? .added : .failed
    }

    /// Takes an address off the account's. Messages being written keep it in their Bcc.
    func removeAlwaysBcc(_ address: String, from id: Account.ID) async {
        guard let account = account(id) else { return }
        _ = await keepAlwaysBcc(account.alwaysBcc.filter { $0.caseInsensitiveCompare(address) != .orderedSame }, of: id)
    }

    private func keepAlwaysBcc(_ addresses: [String], of id: Account.ID) async -> Bool {
        guard let kept = await engine(for: id, report: true, work: { try $0.setAlwaysBcc(accountId: id, addresses: addresses) }) else { return false }
        if let index = allAccounts.firstIndex(where: { $0.id == id }) { allAccounts[index].alwaysBcc = kept }
        return true
    }
}
