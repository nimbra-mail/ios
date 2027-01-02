import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A thread read or starred here while its listing is on its way, read from the engine
/// before the change: the listing lands with the change kept (`AppModel+Changed`).
@MainActor
struct ChangedRowTests {
    private let inbox = ListingKey(account: "i1", mailbox: .inbox)
    private let a = MailThread.ID(account: "i1", thread: "a")
    private let b = MailThread.ID(account: "i1", thread: "b")

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.cached[inbox] = [Fixture.row("a", unread: true), Fixture.row("b", unread: true)] }
        let app = Fixture.app(engine)
        await app.start()
        return (app, engine)
    }

    /// Refreshes the inbox, `change` made once its rows were read and before they land.
    private func refresh(_ app: AppModel, _ engine: FakeEngine, _ change: () async -> Void) async {
        let gate = DispatchSemaphore(value: 0)
        let counted = engine.calls.count { $0 == "counts i1" }
        engine.state.withLock { $0.countsGate = gate }
        let refreshing = Task { await app.refresh(inbox) }
        #expect(await eventually { engine.calls.count { $0 == "counts i1" } > counted })
        await change()
        #expect(app.listings[inbox]?.isRefreshing == true)
        engine.state.withLock { $0.countsGate = nil }
        gate.signal()
        await refreshing.value
    }

    private func row(_ app: AppModel, _ id: Nimbra.MailThread.ID, in key: ListingKey? = nil) -> Nimbra.MailThread? {
        app.listings[key ?? inbox]?.threads.first { $0.id == id }
    }

    @Test func aThreadReadDuringARefreshStaysRead() async {
        let (app, engine) = await started()
        await refresh(app, engine) { await app.markRead(a) }
        #expect(row(app, a)?.isUnread == false)
        #expect(row(app, b)?.isUnread == true)
    }

    @Test func aThreadStarredDuringARefreshStaysStarred() async {
        let (app, engine) = await started()
        await refresh(app, engine) { await app.toggleStar(a) }
        #expect(row(app, a)?.isStarred == true)
        #expect(row(app, b)?.isStarred == false)
    }

    @Test func theLastOfTwoChangesIsKept() async {
        let (app, engine) = await started()
        await refresh(app, engine) {
            await app.markRead(a)
            await app.markUnread(a)
        }
        #expect(row(app, a)?.isUnread == true)
    }

    @Test func manyReadAtOnceDuringARefreshStayRead() async {
        let (app, engine) = await started()
        await refresh(app, engine) { _ = await app.runBulk(.apply(.markRead), on: [a, b]) }
        #expect(row(app, a)?.isUnread == false)
        #expect(row(app, b)?.isUnread == false)
    }

    @Test func allInboxesKeepsItToo() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        var mine = Fixture.row("a", unread: true)
        mine.accountId = "i1"
        var other = Fixture.row("g", unread: true)
        other.accountId = "g1"
        engine.state.withLock { $0.allInboxes = [mine, other] }
        let app = Fixture.app(engine)
        await app.start()
        await app.showAllInboxes()
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.everyGate = gate }
        let refreshing = Task { await app.refreshAllInboxes() }
        #expect(await eventually { app.allInboxesListing?.isRefreshing == true })
        await app.markRead(a)
        engine.state.withLock { $0.everyGate = nil }
        gate.signal()
        await refreshing.value
        #expect(row(app, a, in: .allInboxes)?.isUnread == false)
        #expect(row(app, MailThread.ID(account: "g1", thread: "g"), in: .allInboxes)?.isUnread == true)
    }

    @Test func aRefusedChangeShowsWhatTheListingBrings() async {
        let (app, engine) = await started()
        engine.fail("apply", with: .Failed(message: "The server said no."))
        await refresh(app, engine) { await app.markRead(a) }
        #expect(row(app, a)?.isUnread == true)
    }

    @Test func aRefreshStartedAfterTheChangeSaysHowItIs() async {
        let (app, _) = await started()
        await app.markRead(a)
        // A new reply came, or it was marked unread on another device.
        await app.refresh(inbox)
        #expect(row(app, a)?.isUnread == true)
    }
}
