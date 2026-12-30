/// The two answers to a message that went to several people.
nonisolated struct ReplyChoices: Equatable, Sendable {
    /// Who Reply writes to; nil when they are several.
    let name: String?
    /// How many people Reply all writes to.
    let count: Int
}
