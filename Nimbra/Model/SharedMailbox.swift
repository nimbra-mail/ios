import Foundation

/// A mailbox shared with an account, as Mailboxes lists it: its Inbox, Drafts, Sent,
/// Archive, Spam and Trash first, then its other folders as a tree by name.
nonisolated struct SharedMailbox: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let places: [SharedFolder]
    let folders: [LabelTree.Node]

    /// The mailboxes `folders` are in, by name, then by id.
    static func grouped(_ folders: [SharedFolder]) -> [SharedMailbox] {
        Dictionary(grouping: folders, by: \.group)
            .map { group, folders in
                SharedMailbox(
                    id: group, name: folders.first?.mailbox ?? group,
                    places: folders.filter { $0.role != nil }.sorted { ($0.role?.order ?? 0) < ($1.role?.order ?? 0) },
                    folders: LabelTree.nodes(folders.filter { $0.role == nil }.map(\.label))
                )
            }
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }
}
