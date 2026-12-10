import NimbraCore

/// How a thread is answered: the Thread screen's Reply, Reply all and Forward, and in its
/// More menu Forward as attachment (the latest message as it arrived, an `.eml`).
nonisolated enum Answer: Hashable, Sendable {
    case reply, replyAll, forward, forwardAsAttachment

    var kind: AnswerKind {
        switch self {
        case .reply: .reply
        case .replyAll: .replyAll
        case .forward: .forward
        case .forwardAsAttachment: .forwardAsAttachment
        }
    }
}
