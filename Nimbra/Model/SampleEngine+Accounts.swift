import Foundation
import NimbraCore
import Synchronization

/// The sample's account settings, in memory as the engine keeps them: Always Bcc, off and
/// on, muted, the folders for each job, and Microsoft 365 shared mailboxes.
nonisolated extension SampleEngine {
    func setAlwaysBcc(accountId: String, addresses: [String]) throws -> [String] {
        try change(accountId) { account, _ in
            var kept: [String] = []
            for address in addresses.map({ $0.trimmingCharacters(in: .whitespaces) }) where !address.isEmpty {
                if !kept.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) { kept.append(address) }
            }
            account.alwaysBcc = kept
            return kept
        }
    }

    func turnAccountOff(accountId: String) throws -> Bool {
        let turned = try change(accountId) { account, others in
            guard !account.isOff, others.contains(where: { !$0.isOff }) else { return false }
            account.isOff = true
            return true
        }
        if turned { moveDefault() }
        return turned
    }

    func turnAccountOn(accountId: String) throws -> Bool {
        try change(accountId) { account, _ in
            defer { account.isOff = false }
            return account.isOff
        }
    }

    func muteAccount(accountId: String, muted: Bool) throws {
        try change(accountId) { account, _ in account.isMuted = muted }
    }

    func notifiesAccount(accountId: String) -> Bool {
        guard let account = accounts().first(where: { $0.id == accountId }) else { return true }
        return !account.off && !account.muted && !spaceBook.withLock { $0.isMuted(accountId) }
    }

    func roleFolders(accountId: String) throws -> [RoleFolder] {
        let kind = try change(accountId) { account, _ in account.kind }
        let picked = roles.withLock { $0[accountId] ?? [:] }
        let names = Dictionary(try labels(accountId: accountId).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        if kind == .gmail {
            return [RoleFolder(role: .archive, chosen: picked[.archive], serverLabelId: nil, serverLabelName: nil)]
        }
        let own: [(FolderRole, String)] = [(.archive, "Archive"), (.trash, "Trash"), (.spam, "Spam"), (.sent, "Sent"), (.drafts, "Drafts")]
        return own.map { role, name in
            let chosen = picked[role]
            return RoleFolder(role: role, chosen: chosen, serverLabelId: chosen ?? name, serverLabelName: chosen.flatMap { names[$0] } ?? name)
        }
    }

    func setRoleFolder(accountId: String, role: FolderRole, labelId: String?) throws {
        let kind = try change(accountId) { account, _ in account.kind }
        guard kind != .gmail || role == .archive else { throw NimbraError.Unsupported }
        roles.withLock { all in
            var picked = all[accountId] ?? [:]
            // One folder does one job.
            if let labelId { picked = picked.filter { $0.value != labelId } }
            picked[role] = labelId
            all[accountId] = picked
        }
    }

    func addSharedMailbox(accountId: String, address: String) throws {
        try change(accountId) { account, _ in
            guard account.kind == .microsoft else {
                throw NimbraError.Invalid(message: "Only a Microsoft account can open a shared mailbox this way.")
            }
            account.sharedMailboxes.append(address)
        }
    }

    func removeSharedMailbox(accountId: String, address: String) throws -> Bool {
        try change(accountId) { account, _ in
            let before = account.sharedMailboxes.count
            account.sharedMailboxes.removeAll { $0.caseInsensitiveCompare(address) == .orderedSame }
            return account.sharedMailboxes.count != before
        }
    }

    /// The folders of the account's shared mailboxes, as `labels` lists them.
    func sharedLabels(_ accountId: String) -> [NimbraCore.Label] {
        let addresses = accounts().first { $0.id == accountId }?.sharedMailboxes ?? []
        let places: [(String, SharedRole)] = [("Inbox", .inbox), ("Drafts", .drafts), ("Sent", .sent), ("Archive", .archive), ("Spam", .spam), ("Trash", .trash)]
        return addresses.flatMap { address in
            places.map { name, role in
                NimbraCore.Label(id: "shared:\(address):\(name)", name: name, shared: SharedPlace(group: address, name: address, role: role))
            }
        }
    }
}
