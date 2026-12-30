import SwiftUI

/// Where Gatekeeper opens from an inbox, and how its pages leave: each layout has its own way
/// (a push over the list, or the list's column with the thread beside it).
struct GatekeeperPlace {
    /// The inbox it is over.
    let key: ListingKey?
    let open: () -> Void
    /// The open mail was answered: back to the list.
    let leaveThread: () -> Void
    /// Nobody waits any more: back to the inbox.
    let close: () -> Void

    /// How long the next person is safe from a second tap, as they move under the same button.
    static let secondTap: TimeInterval = 0.4

    /// Answers the sender of `id`, and leaves its page at once. Nothing right after another answer.
    func answer(_ id: MailThread.ID, _ accept: Bool, _ app: AppModel) {
        let now = app.clock.now()
        if let last = app.lastAnswerTap, (0..<Self.secondTap).contains(now.timeIntervalSince(last)) { return }
        app.lastAnswerTap = now
        let sender = app.waitingMail.first { $0.id == id }.flatMap(WaitingSender.init)
        let isLast = app.waitingMail(in: key).allSatisfy { WaitingSender($0) == sender }
        Task { await app.answerSender(of: id, accept: accept) }
        leaveThread()
        if isLast { close() }
    }
}

extension GatekeeperPlace {
    /// Pushed over the inbox `key` lists, in its stack's `pages`.
    init(key: ListingKey?, pages: Binding<[MailboxNavigation.MailboxPage]>) {
        self.init(
            key: key, open: { pages.wrappedValue = [.gatekeeper] }, leaveThread: { pages.wrappedValue = [.gatekeeper] },
            close: { pages.wrappedValue = [] }
        )
    }
}

extension EnvironmentValues {
    /// Nil where an inbox does not open Gatekeeper.
    @Entry var gatekeeper: GatekeeperPlace? = nil
    /// The thread was opened from Gatekeeper: it asks about its sender while they wait.
    @Entry var asksAboutSender = false
}
