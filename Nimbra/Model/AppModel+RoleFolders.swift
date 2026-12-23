import Foundation
import NimbraCore

/// The folders an account uses for Archive, Trash, Spam, Sent and Drafts (Settings › an
/// account › Mailbox behaviors), kept by the engine.
extension AppModel {
    /// The account's jobs and the folders it could use for them. The server lists the
    /// folders first, so the engine knows its own; offline, the folders kept on this iPhone
    /// are offered. Nil when it failed. Network.
    func roleFolders(_ id: Account.ID) async -> RoleFolders? {
        guard let account = accounts.first(where: { $0.id == id }) else { return nil }
        let isGmail = account.kind == .gmail
        let kept = labels(id).map { NimbraCore.Label(id: $0.id, name: $0.name) }
        return await engine(for: id) { engine in
            let listed = try? engine.labels(accountId: id)
            return RoleFolders(roles: try engine.roleFolders(accountId: id), labels: listed ?? kept, isGmail: isGmail)
        }
    }

    /// Uses a folder for a job, or (nil) the server's own again, then lists the account's
    /// mailboxes again: a folder doing a job is no longer among its own. Whether it was
    /// kept; a failure is in `alert`.
    @discardableResult
    func setRoleFolder(_ folder: String?, for role: FolderRole, in id: Account.ID) async -> Bool {
        guard await engine(for: id, report: true, work: { try $0.setRoleFolder(accountId: id, role: role, labelId: folder) }) != nil else { return false }
        // The job's mailbox shows another folder now, and so may every one it took it from.
        let jobs: [Mailbox] = [.done, .allMail, .trash, .spam, .sent, .drafts]
        for key in listings.keys where key.account == id && jobs.contains(key.mailbox) { listings[key] = nil }
        for mailbox in jobs { listings[.every(mailbox)] = nil }
        await refreshLabels(id)
        await refreshCounts(id)
        return true
    }
}
