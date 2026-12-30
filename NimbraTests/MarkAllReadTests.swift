import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Mark all as read: the whole list, past the pages loaded, as one job with Undo; what it
/// says when some may be left; when it is offered. No network.
@MainActor
struct MarkAllReadTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)

    /// A started app whose Gmail inbox lists `ids`, all unread, with a page more.
    private func app(_ ids: [String], more: [NimbraCore.ThreadRow] = [], unread: UInt32? = nil) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            if let unread { state.counts["g1"] = [LabelCount(labelId: "INBOX", unread: unread, total: 0)] }
            state.more[Self.inbox] = ThreadPage(threads: more, nextPage: nil)
        }
        let app = Fixture.app(engine)
        await app.start()
        var listing = Listing(threads: ids.map { Nimbra.MailThread(row: Fixture.row($0, unread: true), account: "g1") })
        listing.nextPage = more.isEmpty ? nil : "p2"
        listing.isFresh = true
        app.listings[Self.inbox] = listing
        return (app, engine)
    }

    private func manyCalls(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { $0.hasPrefix("applyMany") }
    }

    @Test func thePagesNotLoadedAreMarkedTooAndUndoneTogether() async throws {
        let (app, engine) = await app(["a", "b"], more: [Fixture.row("c"), Fixture.row("d", unread: true)], unread: 3)
        await app.markAllRead(in: Self.inbox)
        #expect(manyCalls(engine) == ["applyMany a,b markRead", "applyMany d markRead"])
        #expect(app.inboxThreads.allSatisfy { !$0.isUnread })
        #expect(app.toast?.text == "3 marked as read")

        let undo = try #require(app.toast?.action)
        await app.run(undo)
        #expect(manyCalls(engine).last == "applyMany a,b,d markUnread")
        #expect(app.inboxThreads.filter(\.isUnread).map(\.id.thread) == ["a", "b", "d"])
    }

    @Test func itStopsLoadingOnceAllThatIsUnreadIsListed() async {
        let (app, engine) = await app(["a", "b"], more: [Fixture.row("c")], unread: 2)
        await app.markAllRead(in: Self.inbox)
        #expect(!engine.calls.contains("loadMore p2"))
        #expect(app.toast?.text == "2 marked as read")
    }

    @Test func aPageThatDoesNotComeIsSaid() async {
        let (app, engine) = await app(["a", "b"], more: [Fixture.row("c", unread: true)], unread: 3)
        engine.fail("loadMore", with: .Failed(message: "No."))
        await app.markAllRead(in: Self.inbox)
        #expect(manyCalls(engine) == ["applyMany a,b markRead"])
        #expect(app.toast?.text == "Marked the first 2 as read")
        #expect(app.toast?.action != nil)
    }

    @Test func aListPastTheLimitIsSaid() async {
        let ids = (0..<AppModel.selectAllMost).map { "t\($0)" }
        let (app, engine) = await app(ids, more: [Fixture.row("last", unread: true)], unread: 2001)
        await app.markAllRead(in: Self.inbox)
        #expect(!engine.calls.contains("loadMore p2"))
        #expect(app.toast?.text == "Marked the first \(AppModel.selectAllMost.formatted()) as read")
    }

    @Test(.timeLimit(.minutes(1)))
    func undoIsThereAtOnceAndStopsTheRest() async throws {
        let (app, engine) = await app(["a"], more: [Fixture.row("b", unread: true)], unread: 2)
        // A page already on its way keeps the rest waiting.
        app.listings[Self.inbox]?.isLoadingMore = true
        let marking = Task { await app.markAllRead(in: Self.inbox) }
        while manyCalls(engine).isEmpty { await Task.yield() }
        // Read here already, with Undo, while the rest is still to come.
        #expect(app.inboxThreads.allSatisfy { !$0.isUnread })
        let undo = try #require(app.toast?.action)
        await app.run(undo)
        #expect(app.inboxThreads.allSatisfy { $0.isUnread })
        await marking.value
        #expect(manyCalls(engine) == ["applyMany a markRead", "applyMany a markUnread"])
        #expect(app.toast?.text == "Undone")
        #expect(app.inboxThreads.allSatisfy { $0.isUnread })
    }

    /// The engine counts only the inbox again after a change: the categories' counts it
    /// keeps stay those of the last check for mail.
    @Test(.timeLimit(.minutes(1)))
    func theCategorysCountGoesAtOnceAndComesBackWithUndo() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.counts["g1"] = [
            LabelCount(labelId: "INBOX", unread: 5, total: 0),
            LabelCount(labelId: "CATEGORY_UPDATES", unread: 1, total: 0),
            LabelCount(labelId: "CATEGORY_FORUMS", unread: 1, total: 0),
        ] }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadCachedCounts("g1")
        let updates = ListingKey(account: "g1", mailbox: .split(category: .updates))
        app.listings[updates] = Listing(threads: ["a", "b"].map { Nimbra.MailThread(row: Fixture.row($0, unread: true), account: "g1") }, isFresh: true)
        #expect(app.count(updates.mailbox, in: "g1") == 2)

        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.manyGate = gate }
        let marking = Task { await app.markAllRead(in: updates) }
        while app.toast == nil { await Task.yield() }
        // Before the server answered.
        #expect(app.count(updates.mailbox, in: "g1") == 0)
        #expect(app.inboxUnread("g1") == 3)
        #expect(!app.hasUnread(in: updates))
        engine.state.withLock { $0.manyGate = nil }
        gate.signal()
        await marking.value
        // The older counts the engine keeps do not bring it back.
        #expect(app.count(updates.mailbox, in: "g1") == 0)

        let undo = try #require(app.toast?.action)
        await app.run(undo)
        #expect(app.count(updates.mailbox, in: "g1") == 2)
    }

    @Test func everyAccountsPagesAreMarked() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let imap = ListingKey(account: "i1", mailbox: .inbox)
        engine.state.withLock { state in
            state.counts["g1"] = [LabelCount(labelId: "INBOX", unread: 2, total: 0)]
            state.counts["i1"] = [LabelCount(labelId: "INBOX", unread: 1, total: 0)]
            state.fresh[Self.inbox] = ThreadPage(threads: [Fixture.row("a", unread: true)], nextPage: "p2")
            state.more[Self.inbox] = ThreadPage(threads: [Fixture.row("b", unread: true)], nextPage: nil)
            state.fresh[imap] = ThreadPage(threads: [Fixture.row("x", unread: true)], nextPage: nil)
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.refresh(Self.inbox)
        await app.refresh(imap)
        app.listings[.allInboxes] = Listing(threads: [
            Nimbra.MailThread(row: Fixture.row("a", unread: true), account: "g1"),
            Nimbra.MailThread(row: Fixture.row("x", unread: true), account: "i1"),
        ], isFresh: true)
        await app.markAllRead(in: .allInboxes)
        #expect(Set(manyCalls(engine)) == ["applyMany a markRead", "applyMany x markRead", "applyMany b markRead"])
        #expect(app.toast?.text == "3 marked as read")
    }

    @Test func itIsOfferedOnlyWhileSomethingIsUnread() async {
        let (app, _) = await app(["a"])
        #expect(app.hasUnread(in: Self.inbox))
        await app.markAllRead(in: Self.inbox)
        #expect(!app.hasUnread(in: Self.inbox))
        // Unread further than what is loaded.
        app.unread["g1"] = ["INBOX": 4]
        #expect(app.hasUnread(in: Self.inbox))
    }

    @Test func aCategoryMarksItsOwnMailOnly() async {
        let (app, engine) = await app(["a", "b"])
        let updates = ListingKey(account: "g1", mailbox: .split(category: .updates))
        app.listings[updates] = Listing(threads: [Nimbra.MailThread(row: Fixture.row("b", unread: true), account: "g1")], isFresh: true)
        await app.markAllRead(in: updates)
        #expect(manyCalls(engine) == ["applyMany b markRead"])
        #expect(app.listings[Self.inbox]?.threads.filter(\.isUnread).map(\.id.thread) == ["a"])
    }
}
