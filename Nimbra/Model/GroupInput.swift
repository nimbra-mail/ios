import NimbraCore

/// What a list's groups are made from: while it stays the same, they do too.
nonisolated struct GroupInput: Equatable, Sendable {
    let threads: [MailThread]
    let found: [MailThread]
    let options: GroupOptions
}
