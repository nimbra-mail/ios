import Foundation

/// What a group's menu asks before doing it, fixed when the question opens: mail that
/// arrives meanwhile is not taken along.
nonisolated struct GroupAsk: Equatable, Sendable {
    nonisolated enum Kind: Equatable, Sendable {
        case done, trash, deleteForever
    }

    let kind: Kind
    let ref: SenderGroupRef
    let ids: [MailThread.ID]
    let starred: Int
    /// The sender may have older mail that is not loaded.
    let more: Bool
}
