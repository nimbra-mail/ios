import Foundation
import NimbraCore

/// The folders an account uses for Archive, Trash, Spam, Sent and Drafts, and the ones it
/// can use instead (Settings › an account › Mailbox behaviors), as the Mac offers them.
nonisolated struct RoleFolders: Equatable, Sendable {
    /// A folder to pick, by its id.
    struct Choice: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
    }

    /// Each job, in the engine's order: the folder picked for it and the one doing it.
    var roles: [RoleFolder]
    /// The account's own folders (Gmail: labels), as its server lists them.
    var labels: [NimbraCore.Label]
    /// Gmail: archiving takes mail out of the inbox, and can add a label.
    var isGmail: Bool

    private func folder(_ role: FolderRole) -> RoleFolder? { roles.first { $0.role == role } }

    /// The folder picked for a job; nil for the server's own. A picked folder that is gone
    /// from the server counts as none (`isMissing`).
    func picked(_ role: FolderRole) -> Choice? {
        guard let folder = folder(role), let id = folder.chosen, !isMissing(role) else { return nil }
        let name = folder.serverLabelId == id ? folder.serverLabelName : nil
        return Choice(id: id, name: name ?? labels.first { $0.id == id }?.name ?? id)
    }

    /// The folder picked is gone from the server, so another does its job.
    func isMissing(_ role: FolderRole) -> Bool {
        guard let folder = folder(role), let id = folder.chosen, !labels.contains(where: { $0.id == id }) else { return false }
        // The engine names the folder doing the job once the server's folders were listed;
        // Gmail's jobs are its own, so there only the labels tell.
        return isGmail ? !labels.isEmpty : folder.serverLabelId.map { $0 != id } ?? false
    }

    /// The server's own folder for a job, when the engine names it: while no other is picked.
    func serverName(_ role: FolderRole) -> String? {
        guard let folder = folder(role), folder.chosen == nil || isMissing(role) else { return nil }
        return folder.serverLabelName
    }

    /// The folders offered for a job, by name: the account's own, but for a tag, a shared
    /// mailbox's folder, one the server fixes, a Proton Mail label, and one that does
    /// another job already (one folder does one job).
    func offered(_ role: FolderRole) -> [Choice] {
        var taken: Set<String> = []
        for folder in roles {
            // The server's own folder keeps its job; the one picked keeps the role it is for.
            if let own = folder.serverLabelId, own != folder.chosen { taken.insert(own) }
            if let chosen = folder.chosen, folder.role != role { taken.insert(chosen) }
        }
        var choices = labels.filter { label in
            label.shared == nil && !label.fixed && !label.tag && label.proton != .labels && !taken.contains(label.id)
        }.map { Choice(id: $0.id, name: $0.name) }
        // Doing a job, a folder is no label of the account's while it does it.
        if let picked = picked(role), !choices.contains(where: { $0.id == picked.id }) { choices.append(picked) }
        return choices.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// Emptying this job's folder deletes its mail for good: picking one asks first.
    static func isEmptied(_ role: FolderRole) -> Bool { role == .trash || role == .spam }
}
