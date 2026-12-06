import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A thread's notification goes once it is read: here (read, Done, moved), or elsewhere
/// (the inbox, brought up to date, lists it read).
@MainActor
struct ReadNotificationsTests {
    private let inbox = ListingKey(account: "g1", mailbox: .inbox)

    private func signedIn(_ rows: [NimbraCore.ThreadRow]) async -> (AppModel, FakeNotifier, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.cached[inbox] = rows }
        let app = Fixture.app(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        return (app, notifier, engine)
    }

    @Test func readingAThreadTakesItsNotificationsAway() async {
        let (app, notifier, _) = await signedIn([Fixture.row("a", unread: true), Fixture.row("b", unread: true)])
        notifier.delivered = ["acct:g1:a", "APNS-A", "acct:g1:b"]
        notifier.pushed = ["APNS-A": "acct:g1:a"]

        await app.markRead(MailThread.ID(account: "g1", thread: "a"))
        #expect(notifier.delivered == ["acct:g1:b"])

        await app.markDone(MailThread.ID(account: "g1", thread: "b"))
        #expect(notifier.delivered.isEmpty)
    }

    @Test func openingTheAppClearsNotificationCenter() async {
        let (app, notifier, _) = await signedIn([Fixture.row("a", unread: true)])
        notifier.delivered = ["acct:g1:a", "APNS-B", "acct:g1:back"]
        notifier.pushed = ["APNS-B": "acct:g1:b"]
        notifier.returns = ["acct:g1:back"]
        notifier.pending = ["acct:g1:later": MailNotification(id: "acct:g1:later", account: "g1", thread: "later", title: "", body: "", sound: false, fireDate: .distantFuture)]

        await app.clearDeliveredNotifications()
        #expect(notifier.delivered.isEmpty)
        // A snooze still to come keeps its time.
        #expect(notifier.pending.keys.sorted() == ["acct:g1:later"])
    }

    @Test func starringLeavesTheNotification() async {
        let (app, notifier, _) = await signedIn([Fixture.row("a", unread: true)])
        notifier.delivered = ["acct:g1:a"]
        await app.toggleStar(MailThread.ID(account: "g1", thread: "a"))
        #expect(notifier.delivered == ["acct:g1:a"])
    }

    @Test func readElsewhereGoesAfterTheInboxIsCurrent() async {
        let (app, notifier, engine) = await signedIn([
            Fixture.row("read", unread: false), Fixture.row("unread", unread: true),
            Fixture.row("back", unread: false), Fixture.row("reply", unread: false),
        ])
        notifier.delivered = ["acct:g1:read", "acct:g1:unread", "acct:g1:back", "APNS-R", "acct:g1:gone"]
        notifier.pushed = ["APNS-R": "acct:g1:reply"]
        notifier.returns = ["acct:g1:back"]
        // Shown after the inbox was last brought up to date: the reply is not listed yet.
        notifier.shownAt = ["APNS-R": .distantFuture]

        // Never brought up to date: nothing is known to be read.
        app.inboxCurrentSince = [:]
        await app.withdrawReadNotifications()
        #expect(notifier.delivered.count == 5)

        await app.refresh(inbox)
        await app.withdrawReadNotifications()
        #expect(notifier.delivered == ["acct:g1:unread", "acct:g1:back", "APNS-R", "acct:g1:gone"])
        #expect(engine.calls.contains("refresh g1"))
    }

    @Test func inTheBackgroundTheInboxIsBroughtUpToDateFirst() async {
        let (app, notifier, engine) = await signedIn([Fixture.row("a", unread: true)])
        notifier.delivered = ["acct:g1:a"]
        // Read on another device since.
        engine.state.withLock { $0.fresh[inbox] = ThreadPage(threads: [Fixture.row("a", unread: false)], nextPage: nil) }

        await app.withdrawReadNotificationsInBackground()
        #expect(notifier.delivered.isEmpty)
    }
}
