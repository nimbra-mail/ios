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
        notifier.delivered = ["acct:g1:read", "acct:g1:unread", "acct:g1:back", "APNS-R", "acct:g1:older"]
        // Not listed (the inbox keeps its newest), unread further down: it stays.
        engine.state.withLock { $0.remote["g1"] = ["older": Fixture.row("older", unread: true)] }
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
        #expect(notifier.delivered == ["acct:g1:unread", "acct:g1:back", "APNS-R", "acct:g1:older"])
        #expect(engine.calls.contains("refresh g1"))
    }

    @Test func mailNotListedGoesOnceReadArchivedOrDeletedElsewhere() async {
        let (app, notifier, engine) = await signedIn([Fixture.row("listed", unread: true)])
        notifier.delivered = ["acct:g1:read", "acct:g1:archived", "acct:g1:deleted", "acct:g1:unread", "acct:g1:listed"]
        engine.state.withLock {
            $0.remote["g1"] = [
                "read": Fixture.row("read", unread: false),
                "archived": Fixture.row("archived", unread: true, labels: []),
                "unread": Fixture.row("unread", unread: true),
            ]
        }
        await app.refresh(inbox)
        await app.withdrawReadNotifications()
        #expect(notifier.delivered == ["acct:g1:unread", "acct:g1:listed"])
        // Only the threads the inbox does not list are asked about, in one call.
        let asked = engine.calls.filter { $0.hasPrefix("summaries g1 ") }
        #expect(asked.count == 1)
        #expect(Set(asked.first?.dropFirst("summaries g1 ".count).split(separator: ",").map(String.init) ?? []) == ["read", "archived", "deleted", "unread"])
    }

    @Test func whenTheAccountCannotBeAskedTheNotificationsStay() async {
        let (app, notifier, engine) = await signedIn([])
        notifier.delivered = ["acct:g1:gone"]
        engine.fail("threadSummaries", with: .Offline)
        await app.refresh(inbox)
        await app.withdrawReadNotifications()
        #expect(notifier.delivered == ["acct:g1:gone"])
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
