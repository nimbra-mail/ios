import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A thread taken out of a listing here stays out of what that listing brings back while
/// the server still lists it (Gmail lags a few seconds behind a move), until the server's
/// listing agrees, Undo puts it back, or two minutes have passed (`AppModel+Left`).
@MainActor
struct LeftListingTests {
    private let inbox = ListingKey(account: "i1", mailbox: .inbox)
    private let a = MailThread.ID(account: "i1", thread: "a")

    private func started(_ engine: FakeEngine, clock: TestClock = TestClock()) async -> AppModel {
        engine.state.withLock { $0.cached[inbox] = [Fixture.row("a"), Fixture.row("b")] }
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        return app
    }

    @Test func aThreadMarkedDoneStaysOutOfAStaleRefresh() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = await started(engine)
        await app.markDone(a)
        // The server still lists it, as Gmail does for a few seconds after the move.
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["b"])
    }

    @Test func onceTheServerAgreesTheThreadCanComeBack() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = await started(engine)
        await app.markDone(a)
        engine.state.withLock { $0.cached[inbox] = [Fixture.row("b")] }
        await app.refreshInbox()
        // A new reply brings it back to the inbox: that shows.
        engine.state.withLock { $0.cached[inbox] = [Fixture.row("a"), Fixture.row("b")] }
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["a", "b"])
    }

    @Test func undoShowsTheThreadAgainAndARefreshKeepsIt() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = await started(engine)
        let removal = await app.markDoneFromThread(a)
        await app.undo(try #require(removal))
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["a", "b"])
    }

    @Test func aRefusedDoneKeepsNothingOut() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = await started(engine)
        engine.fail("apply", with: .Failed(message: "The server said no."))
        await app.markDone(a)
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["a", "b"])
    }

    @Test func aThreadIsKeptOutForTwoMinutesAtMost() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let clock = TestClock()
        let app = await started(engine, clock: clock)
        await app.markDone(a)
        clock.advance(by: .seconds(121))
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["a", "b"])
    }

    @Test func allInboxesKeepsADoneThreadOutOfAStaleRefresh() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        var older = Fixture.row("a", at: 1_700_000_000)
        older.accountId = "i1"
        var newer = Fixture.row("b", at: 1_800_000_000)
        newer.accountId = "g1"
        engine.state.withLock { $0.allInboxes = [newer, older] }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        await app.showAllInboxes()
        await app.markDone(MailThread.ID(account: "g1", thread: "b"))
        await app.refreshAllInboxes()
        #expect(app.allInboxesListing?.threads.map(\.id.thread) == ["a"])
    }
}
