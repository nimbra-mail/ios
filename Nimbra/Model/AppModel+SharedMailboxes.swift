import Foundation
import NimbraCore

/// Microsoft 365 shared mailboxes (Settings › an account › Shared mailboxes), such as
/// support@: opened with the account's own sign-in, their folders listed under Shared in
/// Mailboxes. Their mail never counts in the badge, notifies, or shows in All inboxes.
extension AppModel {
    /// The mailboxes shared with an account, with their folders.
    func sharedMailboxes(_ account: Account.ID) -> [SharedMailbox] {
        SharedMailbox.grouped(sharedFolders[account] ?? [])
    }

    /// A shared mailbox's folder by its id; nil for the account's own folders.
    func sharedFolder(_ label: String, in account: Account.ID) -> SharedFolder? {
        sharedFolders[account]?.first { $0.id == label }
    }

    /// Whether a thread is in a shared mailbox: listed in one of its folders.
    func isInSharedMailbox(_ id: MailThread.ID) -> Bool {
        listings.contains { key, listing in
            guard key.account == id.account, case .label(let label) = key.mailbox, sharedFolder(label, in: id.account) != nil else { return false }
            return listing.threads.contains { $0.id == id }
        }
    }

    /// Unread in a shared mailbox's folder; its Drafts count every one, as the account's do.
    func count(_ folder: SharedFolder, in account: Account.ID) -> Int {
        (folder.role == .drafts ? totals : unread)[account]?[folder.id] ?? 0
    }

    /// Opens a shared mailbox beside the account's own, once Microsoft lets the account into
    /// it. A refusal says why, for under the field. Network.
    func addSharedMailbox(_ address: String, to id: Account.ID) async -> AliasAdding {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let host else { return .failed }
        guard isEmailAddress(text: address) else { return .refused(Self.notAnAddress) }
        if let account = account(id), let refusal = Self.sharedRefusal(address, account: account) { return .refused(refusal) }
        do throws(MailError) {
            try await host.call { try $0.addSharedMailbox(accountId: id, address: address) }
        } catch {
            switch error {
            case .invalid(let words): return .refused(words)
            // Microsoft does not say which: no Full Access, no such mailbox, or IMAP off.
            case .failed: return .refused(String(localized: "Microsoft didn’t let you open \(address). Check that you have Full Access to it and that IMAP is on for it (your admin can check both). A new permission can take up to an hour to work."))
            default:
                handle(error, account: id, report: true)
                // Offline shows as a state, which this page has nowhere to show.
                if error == .offline { return .refused(error.message) }
                return .failed
            }
        }
        reached(id)
        await reloadAliases()
        await refreshLabels(id)
        return .added
    }

    /// Takes a shared mailbox off the account; its mail stays on the server.
    func removeSharedMailbox(_ address: String, from id: Account.ID) async {
        guard await engine(for: id, report: true, work: { try $0.removeSharedMailbox(accountId: id, address: address) }) != nil else { return }
        let before = Set((sharedFolders[id] ?? []).map(\.id))
        await reloadAliases()
        // Not from the server yet: its folders go at once, by its address or name.
        sharedFolders[id]?.removeAll {
            $0.mailbox.caseInsensitiveCompare(address) == .orderedSame || $0.group.caseInsensitiveCompare(address) == .orderedSame
        }
        await refreshLabels(id)
        let gone = before.subtracting((sharedFolders[id] ?? []).map(\.id))
        listings = listings.filter { key, _ in
            guard key.account == id, case .label(let label) = key.mailbox else { return true }
            return !gone.contains(label)
        }
    }

    /// Why an address cannot be a shared mailbox of the account, before Microsoft is asked.
    nonisolated static func sharedRefusal(_ address: String, account: Account) -> String? {
        let same = { (other: String) in other.caseInsensitiveCompare(address) == .orderedSame }
        if account.addresses.contains(where: same) { return String(localized: "That is this account’s own address. Add a mailbox shared with it.") }
        if account.sharedMailboxes.contains(where: same) { return String(localized: "That shared mailbox is already there.") }
        if account.sharedMailboxes.count >= mostSharedMailboxes {
            return String(localized: "An account can open at most 10 shared mailboxes.")
        }
        return nil
    }

    /// As many as the engine opens for one account.
    nonisolated static let mostSharedMailboxes = 10

    nonisolated static var notAnAddress: String { String(localized: "That is not an email address.") }
}
