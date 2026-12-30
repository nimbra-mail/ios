import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What an open group and a group's menu do with the conversations: Select all while older
/// mail is on its way, Delete, Delete forever and Move to, through the app.
@MainActor
struct SenderGroupActionsTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)
    private static let trash = ListingKey(account: "g1", mailbox: .trash)
    private static let shop = "news@shop.example.com"
    private static let ref = SenderGroupRef(key: inbox, sender: shop)
    private static let trashed = SenderGroupRef(key: trash, sender: shop)

    /// Two conversations from a shop around one from a friend, in the Inbox and in Trash,
    /// grouping on. `next`: the Inbox has more to load.
    private func started(next: String? = nil) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let rows = [row("s2", at: 40), Fixture.row("a", at: 30, from: "ben@example.com"), row("s1", at: 20)]
        engine.state.withLock { state in
            for key in [Self.inbox, Self.trash] {
                state.cached[key] = rows
                state.fresh[key] = ThreadPage(threads: rows, nextPage: key == Self.inbox ? next : nil)
            }
            state.preferences.groupBySender = true
        }
        let app = Fixture.app(engine)
        await app.start()
        return (app, engine)
    }

    private func row(_ id: String, at seconds: Int64) -> NimbraCore.ThreadRow {
        Fixture.row(id, at: seconds, from: Self.shop)
    }

    private func page(_ ids: [String], next: String? = nil) -> ThreadPage {
        ThreadPage(threads: ids.enumerated().map { row($1, at: Int64(10 - $0)) }, nextPage: next)
    }

    private func members(_ app: AppModel, _ ref: SenderGroupRef = ref) -> [Nimbra.MailThread] {
        app.members(of: Self.shop, in: ref.key, previous: [])
    }

    private func ids(_ threads: [Nimbra.MailThread]) -> [String] {
        threads.map(\.id.thread)
    }

    private func listed(_ app: AppModel, _ key: ListingKey) -> [String] {
        ids(app.listings[key]?.threads ?? [])
    }

    private func calls(_ engine: FakeEngine, _ name: String) -> [String] {
        engine.calls.filter { $0.hasPrefix(name) }
    }

    // MARK: Select all while a page is loading

    /// The group open, its first older page held at `gate`, and Select all tapped.
    private func selectingWhileAPageLoads(
        _ app: AppModel, _ engine: FakeEngine, gate: DispatchSemaphore
    ) async -> (loading: Task<Void, Never>, selecting: Task<Void, Never>) {
        engine.state.withLock { $0.senderGate = gate }
        app.openSenderGroup(Self.ref)
        let loading = Task { await app.loadOlderMail(Self.ref) }
        while app.groupSearches[Self.ref]?.isLoading != true { await Task.yield() }
        app.beginSelecting(in: Self.inbox, sender: Self.shop)
        let selecting = Task { await app.selectAll() }
        while app.selection?.ids.count != 2 { await Task.yield() }
        return (loading, selecting)
    }

    @Test(.timeLimit(.minutes(1))) func selectAllWaitsForAPageAlreadyLoading() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { state in
            state.senderPages["g1 first"] = self.page(["o1"], next: "p2")
            state.senderPages["g1 p2"] = self.page(["o2"])
        }
        let gate = DispatchSemaphore(value: 0)
        let tasks = await selectingWhileAPageLoads(app, engine, gate: gate)
        gate.signal()
        gate.signal()
        await tasks.loading.value
        await tasks.selecting.value
        #expect(app.selection?.ids.count == 4)
    }

    @Test(.timeLimit(.minutes(1))) func selectAllStopsWhenThePageItWaitedForFails() async {
        let (app, engine) = await started(next: "2")
        engine.fail("senderThreads", with: .Offline, times: 10)
        let gate = DispatchSemaphore(value: 0)
        let tasks = await selectingWhileAPageLoads(app, engine, gate: gate)
        for _ in 0..<10 { gate.signal() }
        await tasks.loading.value
        await tasks.selecting.value
        #expect(app.selection?.ids.count == 2)
        // The page under way, and one more try.
        #expect(calls(engine, "senderThreads").count == 2)
    }

    @Test(.timeLimit(.minutes(1))) func cancelEndsASelectAllThatWaits() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.page(["o1"]) }
        let gate = DispatchSemaphore(value: 0)
        let tasks = await selectingWhileAPageLoads(app, engine, gate: gate)
        app.endSelecting()
        // Ends with the page still held.
        await tasks.selecting.value
        #expect(app.selection == nil)
        gate.signal()
        await tasks.loading.value
    }

    @Test(.timeLimit(.minutes(1))) func anAnswerFromAnotherSpaceDoesNotLeaveTheSearchLoading() async {
        let (app, engine) = await started(next: "2")
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.senderGate = gate }
        app.openSenderGroup(Self.ref)
        let loading = Task { await app.loadOlderMail(Self.ref) }
        while app.groupSearches[Self.ref]?.isLoading != true { await Task.yield() }
        app.spaceChanged()
        gate.signal()
        await loading.value
        #expect(app.groupSearches[Self.ref]?.isLoading == false)
    }

    // MARK: One conversation left

    @Test func theOneLeftInAnOpenGroupCanBeSelected() async {
        let (app, engine) = await started()
        app.openSenderGroup(Self.ref)
        let shown = members(app)
        // As the open group does with what it lists.
        app.groupRows[Self.ref] = shown
        await app.markDone(.init(account: "g1", thread: "s2"))
        let left = app.members(of: Self.shop, in: Self.inbox, previous: shown)
        #expect(ids(left) == ["s1"])
        app.groupRows[Self.ref] = left
        app.beginSelecting(in: Self.inbox, with: left.first?.id, sender: Self.shop)
        #expect(ids(app.selectedThreads) == ["s1"])
        app.deselectAll()
        await app.selectAll()
        #expect(ids(app.selectedThreads) == ["s1"])
        #expect(app.isAllSelected)
        await app.actOnSelection(.apply(.markRead))
        #expect(calls(engine, "applyMany") == ["applyMany s1 markRead"])
    }

    // MARK: Select all in the grouped list

    /// The Inbox's page "2" holds only the shop's conversations, which its group takes.
    private func selectingPastAFoldedPage(third: ThreadPage) async -> (AppModel, FakeEngine) {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { state in
            state.morePages["2"] = ThreadPage(threads: [self.row("s0", at: 15)], nextPage: "3")
            state.morePages["3"] = third
        }
        app.beginSelecting(in: Self.inbox)
        return (app, engine)
    }

    @Test(.timeLimit(.minutes(1))) func selectAllGoesOnPastAPageThatFoldsIntoAGroup() async {
        let friend = Fixture.row("b", at: 5, from: "eve@example.com")
        let (app, engine) = await selectingPastAFoldedPage(third: ThreadPage(threads: [friend], nextPage: nil))
        await app.selectAll()
        #expect(ids(app.selectedThreads) == ["a", "b"])
        #expect(calls(engine, "loadMore") == ["loadMore 2", "loadMore 3"])
    }

    /// The same page again and again brings nothing: no more asking.
    @Test(.timeLimit(.minutes(1))) func selectAllStopsAtAPageThatBringsNothingNew() async {
        let again = ThreadPage(threads: [row("s0", at: 15)], nextPage: "2")
        let (app, engine) = await selectingPastAFoldedPage(third: again)
        await app.selectAll()
        #expect(ids(app.selectedThreads) == ["a"])
        #expect(calls(engine, "loadMore").count <= 3)
    }

    /// Conversations in groups count too: they were loaded all the same.
    @Test(.timeLimit(.minutes(1))) func selectAllStopsOnceAsManyAreLoadedAsItMayPick() async {
        let (app, engine) = await started(next: "2")
        let many = (0..<Int64(AppModel.selectAllMost)).map { row("m\($0)", at: 15) }
        engine.state.withLock { state in
            state.morePages["2"] = ThreadPage(threads: many, nextPage: "3")
            state.morePages["3"] = self.page(["o1"])
        }
        app.beginSelecting(in: Self.inbox)
        await app.selectAll()
        #expect(ids(app.selectedThreads) == ["a"])
        #expect(calls(engine, "loadMore") == ["loadMore 2"])
    }

    /// The same under the Unread filter, for the read mail it hides.
    @Test(.timeLimit(.minutes(1))) func selectAllUnderUnreadStopsOnceAsManyAreLoadedAsItMayPick() async {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { state in
            for page in 2..<8 {
                let read = (0..<500).map { Fixture.row("\(page)-\($0)", at: 15, from: "ben@example.com") }
                state.morePages["\(page)"] = ThreadPage(threads: read, nextPage: "\(page + 1)")
            }
        }
        app.preferences.groupBySender = false
        app.inboxFilter = .unread
        app.beginSelecting(in: Self.inbox)
        await app.selectAll()
        #expect(calls(engine, "loadMore").count == 4)
    }

    @Test(.timeLimit(.minutes(1))) func selectAllStopsWhenTheNextPageFails() async {
        let (app, engine) = await selectingPastAFoldedPage(third: ThreadPage(threads: [], nextPage: nil))
        engine.fail("loadMore", with: .Offline, times: 10)
        await app.selectAll()
        #expect(ids(app.selectedThreads) == ["a"])
        #expect(calls(engine, "loadMore") == ["loadMore 2"])
    }

    // MARK: A refused action while older mail arrives

    /// The open group with "o1" found, and `action` refused only after the next page,
    /// which brings "o2", has arrived.
    private func refusedWhileAPageArrives(
        _ app: AppModel, _ engine: FakeEngine, action: @escaping @MainActor () async -> Void,
        shown: @MainActor () -> Bool
    ) async {
        let page = DispatchSemaphore(value: 0)
        let apply = DispatchSemaphore(value: 0)
        engine.state.withLock { state in
            state.senderPages["g1 p2"] = self.page(["o2"], next: "p3")
            state.senderGate = page
            state.applyGate = apply
        }
        engine.fail("apply", with: .Failed(message: "No."))
        let loading = Task { await app.loadOlderMail(Self.ref) }
        while app.groupSearches[Self.ref]?.isLoading != true { await Task.yield() }
        let acting = Task { await action() }
        while !shown() { await Task.yield() }
        page.signal()
        await loading.value
        apply.signal()
        await acting.value
    }

    private func startedWithMoreOlder() async -> (AppModel, FakeEngine) {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.page(["o1"], next: "p2") }
        app.openSenderGroup(Self.ref)
        await app.loadOlderMail(Self.ref)
        return (app, engine)
    }

    private func found(_ app: AppModel) -> [Nimbra.MailThread] {
        app.groupSearches[Self.ref]?.found ?? []
    }

    @Test(.timeLimit(.minutes(1))) func aRefusedDoneKeepsThePageThatArrivedMeanwhile() async {
        let (app, engine) = await startedWithMoreOlder()
        let id = Nimbra.MailThread.ID(account: "g1", thread: "o1")
        await refusedWhileAPageArrives(app, engine) {
            await app.markDone(id)
        } shown: {
            !found(app).contains { $0.id == id }
        }
        #expect(app.groupSearches[Self.ref]?.isLoading == false)
        #expect(Set(ids(found(app))) == ["o1", "o2"])
        #expect(app.groupSearches[Self.ref]?.ask.map(\.next) == ["p3"])
    }

    @Test(.timeLimit(.minutes(1))) func aRefusedStarKeepsThePageThatArrivedMeanwhile() async {
        let (app, engine) = await startedWithMoreOlder()
        let id = Nimbra.MailThread.ID(account: "g1", thread: "o1")
        await refusedWhileAPageArrives(app, engine) {
            await app.toggleStar(id)
        } shown: {
            found(app).contains { $0.id == id && $0.isStarred }
        }
        #expect(app.groupSearches[Self.ref]?.isLoading == false)
        #expect(Set(ids(found(app))) == ["o1", "o2"])
        #expect(found(app).allSatisfy { !$0.isStarred })
        #expect(app.groupSearches[Self.ref]?.ask.map(\.next) == ["p3"])
    }

    @Test(.timeLimit(.minutes(1))) func aRefusedBulkDoneKeepsThePageThatArrivedMeanwhile() async {
        let (app, engine) = await startedWithMoreOlder()
        let id = Nimbra.MailThread.ID(account: "g1", thread: "o1")
        let page = DispatchSemaphore(value: 0)
        engine.state.withLock { state in
            state.senderPages["g1 p2"] = self.page(["o2"], next: "p3")
            state.senderGate = page
        }
        engine.fail("applyMany", with: .Failed(message: "No."))
        let loading = Task { await app.loadOlderMail(Self.ref) }
        while app.groupSearches[Self.ref]?.isLoading != true { await Task.yield() }
        let many = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.manyGate = many }
        let acting = Task { await app.runBulk(.apply(.done), on: [id]) }
        while found(app).contains(where: { $0.id == id }) { await Task.yield() }
        page.signal()
        await loading.value
        many.signal()
        await acting.value
        #expect(app.groupSearches[Self.ref]?.isLoading == false)
        #expect(Set(ids(found(app))) == ["o1", "o2"])
        #expect(app.groupSearches[Self.ref]?.ask.map(\.next) == ["p3"])
    }

    // MARK: The group's menu

    /// The open group of the Inbox with one older conversation found.
    private func startedWithOlder() async -> (AppModel, FakeEngine) {
        let (app, engine) = await started(next: "2")
        engine.state.withLock { $0.senderPages["g1 first"] = self.page(["o1"]) }
        app.openSenderGroup(Self.ref)
        await app.loadOlderMail(Self.ref)
        return (app, engine)
    }

    private func undo(_ app: AppModel) async throws {
        let action = try #require(app.toast?.action)
        await app.run(action)
    }

    @Test func deletingAGroupAndUndoingBringsAllOfItBack() async throws {
        let (app, engine) = await startedWithOlder()
        app.askGroup(.trash, Self.ref, members(app))
        await app.confirmGroup(try #require(app.groupAsk))
        #expect(listed(app, Self.inbox) == ["a"])
        #expect(members(app).isEmpty)
        #expect(calls(engine, "applyMany") == ["applyMany s2,s1,o1 trash"])
        try await undo(app)
        #expect(listed(app, Self.inbox) == ["s2", "a", "s1"])
        #expect(ids(members(app)) == ["s2", "s1", "o1"])
        #expect(calls(engine, "applyMany").count == 2)
    }

    /// Trash shown, and Delete forever asked for the shop's group.
    private func askingToDelete() async throws -> (AppModel, FakeEngine, GroupAsk) {
        let (app, engine) = await started()
        await app.show(Self.trash)
        app.askGroup(.deleteForever, Self.trashed, members(app, Self.trashed))
        return (app, engine, try #require(app.groupAsk))
    }

    @Test func deleteForeverTakesOnlyWhatWasAskedAboutAndIsStillInTrash() async throws {
        let (app, engine, ask) = try await askingToDelete()
        #expect(calls(engine, "deleteThread").isEmpty)
        // Meanwhile one was restored elsewhere and another arrived.
        let now = [row("s3", at: 50), row("s2", at: 40), Fixture.row("a", at: 30, from: "ben@example.com")]
        engine.state.withLock { $0.fresh[Self.trash] = ThreadPage(threads: now, nextPage: nil) }
        await app.refresh(Self.trash)
        await app.confirmGroup(ask)
        #expect(calls(engine, "deleteThread") == ["deleteThread g1 s2"])
        #expect(listed(app, Self.trash) == ["s3", "a"])
    }

    @Test func cancellingTheQuestionDeletesNothing() async throws {
        let (app, engine, _) = try await askingToDelete()
        app.groupAsk = nil
        await app.refresh(Self.trash)
        #expect(calls(engine, "deleteThread").isEmpty)
        #expect(listed(app, Self.trash) == ["s2", "a", "s1"])
    }

    @Test func withoutFullAccessItAsksAndDeletesNothingUntilAllowed() async throws {
        let (app, engine, ask) = try await askingToDelete()
        engine.fail("deleteThread", with: .NeedsFullAccess)
        await app.confirmGroup(ask)
        let waiting = try #require(app.groupNeedsAccess)
        #expect(app.groupAccessAccount(waiting) == "g1")
        // Over: an open group may close again once it is empty.
        #expect(app.deletingForever == 0)
        #expect(listed(app, Self.trash) == ["s2", "a", "s1"])
        // The one refused call, and no other.
        #expect(calls(engine, "deleteThread") == ["deleteThread g1 s2"])
        let granted = await app.grantFullAccess(to: "g1") { _, _ in
            URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=c&state=s")
        }
        #expect(granted)
        await app.confirmGroup(waiting)
        #expect(calls(engine, "deleteThread").suffix(2) == ["deleteThread g1 s2", "deleteThread g1 s1"])
        #expect(listed(app, Self.trash) == ["a"])
    }

    /// Asked from the list's menu, the group closed: a mail check during Google's sign-in.
    @Test(.timeLimit(.minutes(1))) func aMailCheckDuringTheSignInLeavesNoOlderConversationOut() async throws {
        let (app, engine) = await started()
        engine.state.withLock { state in
            state.fresh[Self.trash]?.nextPage = "2"
            state.senderPages["g1 first"] = self.page(["o1"])
        }
        await app.show(Self.trash)
        app.openSenderGroup(Self.trashed)
        await app.loadOlderMail(Self.trashed)
        app.closeSenderGroup(in: Self.trash)
        app.askGroup(.deleteForever, Self.trashed, members(app, Self.trashed))
        let ask = try #require(app.groupAsk)
        #expect(ids(members(app, Self.trashed)) == ["s2", "s1", "o1"])
        app.groupAsk = nil
        engine.fail("deleteThread", with: .NeedsFullAccess)
        await app.confirmGroup(ask)
        let waiting = try #require(app.groupNeedsAccess)
        // Continue tapped: the question goes as Google's page comes up.
        app.groupNeedsAccess = nil
        await app.allowGroupDelete(waiting) { _, _ in
            await app.refresh(Self.trash)
            return URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=c&state=s")
        }
        #expect(calls(engine, "deleteThread").dropFirst() == ["deleteThread g1 s2", "deleteThread g1 s1", "deleteThread g1 o1"])
        // Over, a mail check forgets what the group found, as any closed group's.
        await app.refresh(Self.trash)
        #expect(app.groupSearches[Self.trashed] == nil)
    }

    @Test func fullAccessIsAskedForTheGmailAccountOfWhatIsLeft() async {
        let (app, _) = await started()
        app.allAccounts.append(Account(Fixture.imap))
        let key = ListingKey(account: "", mailbox: .trash)
        let threads = [("i1", "m1"), ("g1", "s1")].map { Nimbra.MailThread(row: row($0.1, at: 10), account: $0.0) }
        app.listings[key] = Listing(threads: threads)
        app.askGroup(.deleteForever, SenderGroupRef(key: key, sender: Self.shop), threads)
        #expect(app.groupAsk.flatMap(app.groupAccessAccount) == "g1")
    }

    @Test func movingAGroupTakesAllOfItWithOneUndo() async throws {
        let (app, engine) = await startedWithOlder()
        app.moveGroup(Self.ref, members(app))
        // As the sheet does once a label is picked.
        let request = try #require(app.groupLabelling)
        let label = MailLabel(id: "L1", name: "Travel", index: 0, color: nil)
        await app.runBulk(.move(label, leavesInbox: app.source(of: request.thread).isInboxLike), on: request.threads)
        #expect(listed(app, Self.inbox) == ["a"])
        #expect(members(app).isEmpty)
        #expect(calls(engine, "relabelMany") == ["relabelMany s2,s1,o1 +[\"L1\"] -[]"])
        try await undo(app)
        #expect(listed(app, Self.inbox) == ["s2", "a", "s1"])
        #expect(ids(members(app)) == ["s2", "s1", "o1"])
        #expect(app.toast?.action == nil)
    }

    @Test func moveToIsNotOfferedAcrossAccountsNorInTrashAndSpam() async {
        let (app, _) = await started()
        let mine = members(app)
        let other = Nimbra.MailThread(row: row("m1", at: 5), account: "i1")
        #expect(app.canMoveGroup(Self.ref, mine))
        #expect(!app.canMoveGroup(Self.ref, mine + [other]))
        #expect(!app.canMoveGroup(Self.trashed, mine))
        let spam = SenderGroupRef(key: ListingKey(account: "g1", mailbox: .spam), sender: Self.shop)
        #expect(!app.canMoveGroup(spam, mine))
    }
}
