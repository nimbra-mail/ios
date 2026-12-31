import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Group mail by sender: where a group's row stands in a list, and what the list and the open
/// group do with it. Which conversations share a row is the engine's (`SenderGroup`).
@MainActor
struct SenderGroupingTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)
    private static let shop = "news@shop.example.com"

    private func thread(_ id: String, at seconds: Int, unread: Bool = false) -> Nimbra.MailThread {
        Nimbra.MailThread(row: Fixture.row(id, unread: unread, at: Int64(seconds)), account: "g1")
    }

    private func group(_ threads: [Nimbra.MailThread]) -> SenderThreads {
        SenderThreads(sender: Self.shop, threads: threads)
    }

    private func shown(_ entries: [ListEntry]) -> [String] {
        entries.map { entry in
            switch entry {
            case .thread(let thread): thread.id.thread
            case .group(_, let threads): threads.map(\.id.thread).joined(separator: "+")
            }
        }
    }

    // MARK: The list

    @Test func aGroupStandsWhereItsNewestDoesAndItsRowsNowhereElse() {
        let loaded = [thread("a", at: 50), thread("s2", at: 40), thread("b", at: 30), thread("s1", at: 20)]
        let entries = listEntries(loaded: loaded, groups: [group([loaded[1], loaded[3]])], hasMore: false)
        #expect(shown(entries) == ["a", "s2+s1", "b"])
    }

    @Test func conversationsBeyondThePageAreCounted() {
        let loaded = [thread("s3", at: 40), thread("b", at: 30)]
        let groups = [group([thread("s3", at: 40), thread("s2", at: 10), thread("s1", at: 5)])]
        #expect(shown(listEntries(loaded: loaded, groups: groups, hasMore: true)) == ["s3+s2+s1", "b"])
    }

    @Test func aGroupWaitsUntilTheListReachesItsNewest() {
        let loaded = [thread("a", at: 50), thread("b", at: 30)]
        let groups = [group([thread("s2", at: 10), thread("s1", at: 5)])]
        #expect(shown(listEntries(loaded: loaded, groups: groups, hasMore: true)) == ["a", "b"])
        #expect(shown(listEntries(loaded: loaded, groups: groups, hasMore: false)) == ["a", "b", "s2+s1"])
    }

    @Test func aGroupOfOneIsAPlainRow() {
        let loaded = [thread("s1", at: 40)]
        #expect(shown(listEntries(loaded: loaded, groups: [group(loaded)], hasMore: false)) == ["s1"])
    }

    @Test func aLoadedCopyIsTheOneShown() {
        let loaded = [thread("s2", at: 40), thread("s1", at: 20)]
        let stale = group([thread("s2", at: 40, unread: true), thread("s1", at: 20)])
        guard case .group(_, let threads) = listEntries(loaded: loaded, groups: [stale], hasMore: false).first else {
            Issue.record("no group")
            return
        }
        #expect(threads.allSatisfy { !$0.isUnread })
    }

    // MARK: The app

    private static let ref = SenderGroupRef(key: inbox, sender: shop)

    /// Two conversations from a shop and one from a friend, grouping on. `next`: the list
    /// has more to load.
    private func started(next: String? = nil, conversations: Bool = true) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let rows = [
            Fixture.row("s2", unread: true, at: 40, from: Self.shop), Fixture.row("a", at: 30, from: "ben@example.com"),
            Fixture.row("s1", at: 20, from: Self.shop),
        ]
        engine.state.withLock { state in
            state.cached[Self.inbox] = rows
            state.fresh[Self.inbox] = ThreadPage(threads: rows, nextPage: next)
            state.preferences.groupBySender = true
            state.preferences.conversations = conversations
            if !conversations {
                state.messagePages[Self.inbox] = ThreadPage(threads: rows, nextPage: next)
            }
        }
        let app = Fixture.app(engine)
        await app.start()
        return (app, engine)
    }

    private func entries(_ app: AppModel) -> [String] {
        shown(app.entries(in: Self.inbox, threads: app.listings[Self.inbox]?.threads ?? []))
    }

    private func members(_ app: AppModel, _ previous: [Nimbra.MailThread] = []) -> [Nimbra.MailThread] {
        app.members(of: Self.shop, in: Self.inbox, previous: previous)
    }

    private func older(_ ids: [String], next: String? = nil) -> ThreadPage {
        ThreadPage(threads: ids.enumerated().map { Fixture.row($1, at: Int64(10 - $0), from: Self.shop) }, nextPage: next)
    }

    private func open(_ app: AppModel) async {
        app.openSenderGroup(Self.ref)
        await app.loadOlderMail(Self.ref)
    }

    @Test func offAListHasNoGroupsAndTheEngineIsNotAsked() async {
        let (app, engine) = await started()
        app.preferences.groupBySender = false
        engine.state.withLock { $0.calls = [] }
        #expect(entries(app) == ["s2", "a", "s1"])
        #expect(!engine.calls.contains { $0.hasPrefix("senderGroups") })
    }

    @Test func theEngineIsAskedOncePerChangeNotPerRedraw() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.calls = [] }
        #expect(entries(app) == ["s2+s1", "a"])
        #expect(entries(app) == ["s2+s1", "a"])
        #expect(engine.calls.count { $0.hasPrefix("senderGroups") } == 1)
    }

    @Test func messageRowsAreGroupedFromTheListItself() async {
        let (app, _) = await started(conversations: false)
        #expect(entries(app) == ["s2+s1", "a"])
    }

    @Test func theCountMayGrowWhileTheListHasMore() async {
        let (app, _) = await started(next: "2")
        #expect(app.hasOlderMail(Self.ref))
        let (whole, _) = await started()
        #expect(!whole.hasOlderMail(Self.ref))
    }

    /// The arrows of an open conversation: a group is stepped over, and gone through once open.
    @Test func goingToTheNextOneStepsOverGroups() async {
        let (app, _) = await started()
        #expect(app.readingOrder(in: .listing(Self.inbox)).map(\.thread) == ["a"])
        #expect(app.readingOrder(in: .inbox).map(\.thread) == ["a"])
        app.openSenderGroup(Self.ref)
        #expect(app.readingOrder(in: .inbox).map(\.thread) == ["s2", "s1"])
        app.closeSenderGroup(in: Self.inbox)
        app.preferences.groupBySender = false
        #expect(app.readingOrder(in: .inbox).map(\.thread) == ["s2", "a", "s1"])
    }

    @Test func selectAllLeavesGroupsOut() async {
        let (app, _) = await started()
        #expect(app.selectableThreads(in: Self.inbox).map(\.id.thread) == ["a"])
    }

    @Test func markingAllReadTakesGroupedConversationsToo() async {
        let (app, _) = await started()
        await app.markAllRead(in: Self.inbox)
        #expect(members(app).allSatisfy { !$0.isUnread })
    }

    @Test func theOpenGroupKeepsItsLastConversationAndEmptiesWithIt() async {
        let (app, _) = await started()
        let both = members(app)
        #expect(both.map(\.id.thread) == ["s2", "s1"])
        await app.markDone(both[0].id)
        let one = members(app, both)
        #expect(one.map(\.id.thread) == ["s1"])
        await app.markDone(one[0].id)
        #expect(members(app, one).isEmpty)
    }

    @Test func openingAGroupMarksNothingRead() async {
        let (app, engine) = await started()
        await open(app)
        #expect(!engine.calls.contains { $0.hasPrefix("apply") })
    }

    // MARK: The group's menu

    @Test func aGroupIsDoneAsOneActionWithOneUndo() async {
        let (app, _) = await started()
        app.askGroup(.done, Self.ref, members(app))
        #expect(app.groupAsk?.ids.count == 2)
        await app.confirmGroup(app.groupAsk!)
        #expect(entries(app) == ["a"])
    }

    @Test func mailArrivingWhileTheQuestionIsOpenStays() async {
        let (app, engine) = await started()
        app.askGroup(.trash, Self.ref, members(app))
        let late = Fixture.row("s3", at: 50, from: Self.shop)
        engine.state.withLock { $0.fresh[Self.inbox]?.threads.insert(late, at: 0) }
        await app.refreshInbox()
        await app.confirmGroup(app.groupAsk!)
        #expect(entries(app) == ["s3", "a"])
    }

    @Test func markingAGroupReadAsksOnlyForItsUnreadOnes() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.calls = [] }
        await app.markGroupRead(members(app))
        #expect(members(app).allSatisfy { !$0.isUnread })
        #expect(engine.calls.contains { $0.contains("s2") })
        #expect(!engine.calls.contains { $0.hasPrefix("apply") && $0.contains("s1") })
    }

    // MARK: Older mail

    @Test func olderMailJoinsAndTheCountBecomesExact() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.older(["s1", "o1", "o2"]) }
        await open(app)
        #expect(members(app).map(\.id.thread) == ["s2", "s1", "o1", "o2"])
        #expect(!app.hasOlderMail(Self.ref))
        #expect(app.thread(Nimbra.MailThread.ID(account: "g1", thread: "o1"))?.subject == "Subject o1")
    }

    @Test func anEmptyPageWaitsForAScroll() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { state in
            state.senderPages["g1 first"] = ThreadPage(threads: [], nextPage: "p2")
            state.senderPages["g1 p2"] = self.older(["o1"])
        }
        await open(app)
        await app.loadOlderMail(Self.ref)
        #expect(members(app).count == 2)
        app.wakeOlderMail(Self.ref)
        await app.loadOlderMail(Self.ref)
        #expect(members(app).count == 3)
    }

    @Test func offlineSaysSoAndAScrollTriesAgain() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.failures["senderThreads"] = (.Offline, 1) }
        await open(app)
        #expect(app.groupSearches[Self.ref]?.isOffline == true)
        engine.state.withLock { state in
            state.failures = [:]
            state.senderPages["g1 first"] = self.older(["o1"])
        }
        app.wakeOlderMail(Self.ref)
        await app.loadOlderMail(Self.ref)
        #expect(members(app).count == 3)
    }

    @Test func aLateAnswerAfterTheGroupClosedChangesNothing() async {
        let (app, engine) = await started(next: "2")
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { state in
            state.senderGate = gate
            state.senderPages["g1 first"] = self.older(["o1"])
        }
        app.openSenderGroup(Self.ref)
        let asking = Task { await app.loadOlderMail(Self.ref) }
        while app.groupSearches[Self.ref]?.isLoading != true { await Task.yield() }
        app.closeSenderGroup(in: Self.inbox)
        gate.signal()
        await asking.value
        #expect(app.groupSearches[Self.ref]?.found.isEmpty == true)
    }

    @Test func whatAGroupFoundGoesWithTheNextMailCheckAfterItCloses() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.older(["o1"]) }
        await open(app)
        await app.refreshInbox()
        #expect(members(app).count == 3)
        app.closeSenderGroup(in: Self.inbox)
        await app.refreshInbox()
        #expect(members(app).count == 2)
    }

    /// Read to its end under the Unread filter, it may still have older read mail.
    @Test func whatUnreadFoundSaysNothingAboutAll() async {
        let (app, _) = await started(next: "2")
        app.inboxFilter = .unread
        await open(app)
        #expect(!app.hasOlderMail(Self.ref))
        app.closeSenderGroup(in: Self.inbox)
        app.inboxFilter = .all
        #expect(app.hasOlderMail(Self.ref))
    }

    /// Under the Unread filter an older one goes once read, as the list's own do.
    @Test func theLastOneOfAnUnreadGroupGoesOnceRead() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.older(["o1"]) }
        app.inboxFilter = .unread
        await open(app)
        for id in ["s2", "s1", "o1"] { app.update(.init(account: "g1", thread: id)) { $0.isUnread = true } }
        var listed = members(app)
        #expect(listed.map(\.id.thread) == ["s2", "s1", "o1"])
        for id in ["s2", "s1", "o1"] {
            app.update(.init(account: "g1", thread: id)) { $0.isUnread = false }
            listed = members(app, listed)
        }
        #expect(listed.isEmpty)
    }

    @Test func aFoundConversationCanBePutAwayAndBroughtBack() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.older(["o1"]) }
        await open(app)
        app.askGroup(.done, Self.ref, members(app))
        #expect(app.groupAsk?.more == false)
        let result = await app.runBulk(.apply(.done), on: app.groupAsk!.ids)
        #expect(entries(app) == ["a"])
        if let result { await app.undoBulk(result) }
        #expect(members(app).map(\.id.thread) == ["s2", "s1", "o1"])
    }

    @Test func selectAllInAnOpenGroupLoadsTheOlderOnes() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { state in
            state.senderPages["g1 first"] = ThreadPage(threads: [], nextPage: "p2")
            state.senderPages["g1 p2"] = self.older(["o1", "o2"])
        }
        app.openSenderGroup(Self.ref)
        app.beginSelecting(in: Self.inbox, sender: Self.shop)
        await app.selectAll()
        #expect(app.selection?.ids.count == 4)
    }

    // MARK: Navigation

    @Test func anOpenGroupStaysUnderItsThread() {
        var navigation = MailboxNavigation()
        let ref = SenderGroupRef(key: Self.inbox, sender: Self.shop)
        let id = Nimbra.MailThread.ID(account: "g1", thread: "s2")
        navigation.inboxPages = [.senderGroup(ref), .thread(id)]
        #expect(navigation.inboxPages == [.senderGroup(ref), .thread(id)])
        #expect(navigation.inboxThread == id)
        navigation.list = .listing(.allInboxes)
        #expect(navigation.inboxPages == [.thread(id)] || navigation.inboxPages.isEmpty)

        navigation.mailboxPath = [.mailbox(.allInboxes), .senderGroup(ref)]
        navigation.mailboxThreadPath = [id]
        #expect(navigation.mailboxPath == [.mailbox(.allInboxes), .senderGroup(ref), .thread(id)])
    }
}
