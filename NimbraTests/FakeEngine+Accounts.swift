import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// The account settings, kept as the engine keeps them, each change recorded.
nonisolated extension FakeEngine {
    /// What every call that opens an account turned off throws.
    static let turnedOff = NimbraError.Invalid(message: "This account is turned off. Turn it on in Settings to use it.")

    private func change<T: Sendable>(_ id: String, _ change: (inout NimbraCore.Account) -> T) throws -> T {
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == id }) else {
                throw NimbraError.Invalid(message: "There is no such account.")
            }
            return change(&state.accounts[index])
        }
    }

    func setAlwaysBcc(accountId: String, addresses: [String]) throws -> [String] {
        try record("setAlwaysBcc \(accountId) \(addresses.joined(separator: ","))", "setAlwaysBcc")
        return try change(accountId) { account in
            account.alwaysBcc = addresses
            return addresses
        }
    }

    func turnAccountOff(accountId: String) throws -> Bool {
        try record("turnAccountOff \(accountId)", "turnAccountOff")
        let othersOn = state.withLock { $0.accounts.contains { $0.id != accountId && !$0.off } }
        guard othersOn else { return false }
        return try change(accountId) { account in
            defer { account.off = true }
            return !account.off
        }
    }

    func turnAccountOn(accountId: String) throws -> Bool {
        try record("turnAccountOn \(accountId)", "turnAccountOn")
        return try change(accountId) { account in
            defer { account.off = false }
            return account.off
        }
    }

    func muteAccount(accountId: String, muted: Bool) throws {
        try record("muteAccount \(accountId) \(muted)", "muteAccount")
        try change(accountId) { $0.muted = muted }
    }

    func notifiesAccount(accountId: String) -> Bool {
        state.withLock { state in
            guard let account = state.accounts.first(where: { $0.id == accountId }) else { return true }
            return !account.off && !account.muted && !state.spaceBook.isMuted(accountId)
        }
    }

    func roleFolders(accountId: String) throws -> [RoleFolder] {
        try record("roleFolders \(accountId)", "roleFolders")
        return state.withLock { $0.roleFolders[accountId] ?? [] }
    }

    func setRoleFolder(accountId: String, role: FolderRole, labelId: String?) throws {
        try record("setRoleFolder \(accountId) \(role) \(labelId ?? "server")", "setRoleFolder")
        state.withLock { state in
            guard let index = state.roleFolders[accountId]?.firstIndex(where: { $0.role == role }) else { return }
            state.roleFolders[accountId]?[index].chosen = labelId
        }
    }

    func addSharedMailbox(accountId: String, address: String) throws {
        try record("addSharedMailbox \(accountId) \(address)", "addSharedMailbox")
        try change(accountId) { $0.sharedMailboxes.append(address) }
    }

    func removeSharedMailbox(accountId: String, address: String) throws -> Bool {
        try record("removeSharedMailbox \(accountId) \(address)", "removeSharedMailbox")
        return try change(accountId) { account in
            let before = account.sharedMailboxes.count
            account.sharedMailboxes.removeAll { $0 == address }
            return account.sharedMailboxes.count != before
        }
    }
}
