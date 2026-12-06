import Foundation

/// A change to an account's labels waiting on the person: a name and a place (the Edit
/// label and New label sheet), or a delete to confirm.
nonisolated enum LabelEdit: Identifiable, Hashable, Sendable {
    /// A new label, put on `thread` when there is one, inside the label named `inside`
    /// when there is one.
    case new(account: Account.ID, thread: MailThread.ID?, inside: String? = nil)
    /// Its name and the label it is inside.
    case rename(MailLabel, account: Account.ID)
    case delete(MailLabel, account: Account.ID)

    var id: Self { self }
}
