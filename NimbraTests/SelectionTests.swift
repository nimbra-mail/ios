import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Selecting many conversations and acting on them as one job: what is picked, what the
/// bar offers by mailbox, batches through `applyMany`/`relabelMany`, outcomes, Undo as one
/// inverse job, and Stop ending only what has not gone out.
@MainActor
struct SelectionTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)

    /// A started app whose Gmail inbox lists `ids`, in that order.
    private func app(_ ids: [String], unread: Set<String> = [], engine: FakeEngine = FakeEngine(accounts: [Fixture.gmail])) async -> (AppModel, FakeEngine) {
        let app = Fixture.app(engine)
        await app.start()
        app.listings[Self.inbox] = Listing(threads: ids.map { Nimbra.MailThread(row: Fixture.row($0, unread: unread.contains($0)), account: "g1") })
        return (app, engine)
    }

    private func id(_ thread: String, _ account: String = "g1") -> Nimbra.MailThread.ID {
        Nimbra.MailThread.ID(account: account, thread: thread)
    }

    private func listed(_ app: AppModel, _ key: ListingKey = inbox) -> [String] {
        app.listings[key]?.threads.map(\.id.thread) ?? []
    }

    private func manyCalls(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { $0.hasPrefix("applyMany") || $0.hasPrefix("relabelMany") }
    }

    /// An engine whose batches wait for `gate`, saying when each starts.
    private func held(_ engine: FakeEngine) -> (DispatchSemaphore, AsyncStream<[String]>) {
        let gate = DispatchSemaphore(value: 0)
        let (started, starting) = AsyncStream.makeStream(of: [String].self)
        engine.state.withLock { state in
            state.manyGate = gate
            state.manyStarted = starting
        }
        return (gate, started)
    }

    // MARK: Selection

    @Test func pickingTogglingAndExtending() async {
        let (app, _) = await app(["a", "b", "c", "d", "e"])
        #expect(!app.isSelecting(in: Self.inbox))
        app.beginSelecting(in: Self.inbox, with: id("b"))
        #expect(app.isSelecting(in: Self.inbox))
        #expect(app.selectedThreads.map(\.id.thread) == ["b"])

        app.extendSelection(to: id("d"))
        #expect(app.selectedThreads.map(\.id.thread) == ["b", "c", "d"])
        app.toggleSelected(id("c"))
        #expect(app.selectedThreads.map(\.id.thread) == ["b", "d"])
        // Extending goes up as well, from the last row picked or unpicked.
        app.extendSelection(to: id("a"))
        #expect(app.selectedThreads.map(\.id.thread) == ["a", "b", "c", "d"])

        app.endSelecting()
        #expect(app.selection == nil)
        #expect(app.selectedThreads.isEmpty)
    }

    @Test func selectAllAndDeselectAll() async {
        let (app, _) = await app(["a", "b", "c"])
        app.beginSelecting(in: Self.inbox)
        #expect(app.selectedThreads.isEmpty)
        #expect(!app.isAllSelected)
        await app.selectAll()
        #expect(app.isAllSelected)
        #expect(app.selectedThreads.count == 3)
        app.deselectAll()
        #expect(app.selectedThreads.isEmpty)
        #expect(app.isSelecting(in: Self.inbox))
    }

    @Test func selectAllLoadsTheRestOfTheMailbox() async {
        let (app, engine) = await app(["a", "b"])
        app.listings[Self.inbox]?.nextPage = "p2"
        engine.state.withLock { $0.more[Self.inbox] = ThreadPage(threads: [Fixture.row("c"), Fixture.row("d")], nextPage: nil) }
        app.beginSelecting(in: Self.inbox)
        await app.selectAll()
        #expect(engine.calls.contains("loadMore p2"))
        #expect(app.selectedThreads.map(\.id.thread) == ["a", "b", "c", "d"])
    }

    @Test func aThreadThatLeftTheListIsNoLongerPicked() async {
        let (app, _) = await app(["a", "b"])
        app.beginSelecting(in: Self.inbox, with: id("a"))
        app.toggleSelected(id("b"))
        app.listings[Self.inbox]?.threads.removeAll { $0.id == id("a") }
        #expect(app.selectedThreads.map(\.id.thread) == ["b"])
    }

    // MARK: What the bar offers

    @Test func optionsFollowEachMailboxsRules() {
        let unread = Nimbra.MailThread(row: Fixture.row("a", unread: true), account: "g1")
        let read = Nimbra.MailThread(row: Fixture.row("b"), account: "g1")
        let other = Nimbra.MailThread(row: Fixture.row("c"), account: "i1")
        let labels: (String) -> Bool? = { $0 == "g1" }

        let inbox = BulkOptions(mailbox: .inbox, threads: [unread, read], hasLabels: labels)
        #expect(inbox.primary == .apply(.done))
        #expect(inbox.read == .markRead)
        #expect(inbox.star == .star)
        #expect(inbox.account == "g1")
        #expect(inbox.canLabel && inbox.canSnooze && inbox.canReportSpam)
        #expect(!inbox.deletesForever)

        let trash = BulkOptions(mailbox: .trash, threads: [read], hasLabels: labels)
        #expect(trash.primary == .restore(.untrash, from: .trash))
        #expect(trash.read == .markUnread)
        #expect(trash.deletesForever)
        #expect(!trash.canReportSpam && !trash.canSnooze)

        let spam = BulkOptions(mailbox: .spam, threads: [read], hasLabels: labels)
        #expect(spam.primary == .restore(.notSpam, from: .spam))
        #expect(!spam.canReportSpam)

        let done = BulkOptions(mailbox: .done, threads: [read], hasLabels: labels)
        #expect(done.primary == .restore(.moveToInbox, from: .done))

        // A label's own list has no Done; two accounts have no Label or Move to; folders
        // (IMAP) have Move to but no Label.
        let label = BulkOptions(mailbox: .label(id: "L1"), threads: [read, other], hasLabels: labels)
        #expect(label.primary == nil)
        #expect(label.account == nil)
        #expect(!label.canLabel)
        let folders = BulkOptions(mailbox: .inbox, threads: [other], hasLabels: labels)
        #expect(folders.account == "i1")
        #expect(!folders.canLabel)

        var starred = read
        starred.isStarred = true
        #expect(BulkOptions(mailbox: .inbox, threads: [starred], hasLabels: labels).star == .unstar)
    }

    // MARK: One job

    @Test func doneOnASelectionIsOneCallAndOneToast() async throws {
        let (app, engine) = await app(["a", "b", "c", "d"])
        app.beginSelecting(in: Self.inbox, with: id("a"))
        app.toggleSelected(id("c"))
        await app.actOnSelection(.apply(.done))
        #expect(app.selection == nil)
        #expect(listed(app) == ["b", "d"])
        #expect(manyCalls(engine) == ["applyMany a,c done"])
        #expect(app.toast?.text == "2 marked done")
        #expect(app.toast?.progress == nil)
        #expect(app.toast?.action != nil)
    }

    @Test func batchesGoAccountByAccountAtMostTheBatchSize() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let (app, _) = await app(["a", "b", "c"], engine: engine)
        let imap = ListingKey(account: "i1", mailbox: .inbox)
        app.listings[imap] = Listing(threads: ["x", "y"].map { Nimbra.MailThread(row: Fixture.row($0), account: "i1") })
        app.bulkBatchSize = 2
        await app.runBulk(.apply(.markRead), on: [id("a"), id("x", "i1"), id("b"), id("c"), id("y", "i1")])
        #expect(manyCalls(engine) == ["applyMany a,b markRead", "applyMany c markRead", "applyMany x,y markRead"])
        #expect(app.listings[Self.inbox]?.threads.allSatisfy { !$0.isUnread } == true)
    }

    @Test func refusedThreadsArePutBackAndSaid() async throws {
        let (app, engine) = await app(["a", "b", "c"])
        engine.state.withLock { $0.manyOutcomes["b"] = .failed(reason: "It is not there any more.") }
        let result = try #require(await app.runBulk(.apply(.trash), on: [id("a"), id("b"), id("c")]))
        #expect(result.went.map(\.id.thread) == ["a", "c"])
        #expect(result.failed.map(\.item.id.thread) == ["b"])
        #expect(listed(app) == ["b"])
        #expect(app.toast?.text == "2 moved to trash. 1 couldn’t be changed: It is not there any more")
        #expect(app.toast?.icon == .alert)
    }

    @Test func aBatchThatFailsWholeFailsEachThread() async throws {
        let (app, engine) = await app(["a", "b"])
        engine.fail("applyMany", with: .Failed(message: "No."))
        let result = try #require(await app.runBulk(.apply(.spam), on: [id("a"), id("b")]))
        #expect(result.went.isEmpty)
        #expect(result.failed.count == 2)
        #expect(listed(app) == ["a", "b"])
        #expect(app.alert == nil)
        #expect(app.toast?.action == nil)
    }

    @Test func queuedOfflineStaysDoneAndCanBeUndone() async throws {
        let (app, engine) = await app(["a", "b"])
        engine.state.withLock { $0.outcome = .queued }
        let result = try #require(await app.runBulk(.apply(.done), on: [id("a"), id("b")]))
        #expect(result.went.count == 2)
        #expect(app.isOffline)
        #expect(listed(app).isEmpty)
        #expect(app.toast?.action != nil)
    }

    // MARK: Undo

    @Test func undoReversesTheWholeJobInOneCall() async throws {
        let (app, engine) = await app(["a", "b", "c", "d"])
        let result = try #require(await app.runBulk(.apply(.done), on: [id("a"), id("c")]))
        #expect(listed(app) == ["b", "d"])

        let action = try #require(app.toast?.action)
        await app.run(action)
        #expect(listed(app) == ["a", "b", "c", "d"])
        #expect(manyCalls(engine).last == "applyMany a,c \(try #require(undoAction(action: .done)))")
        #expect(app.toast?.text == "Undone")
        // No Undo of the Undo.
        #expect(app.toast?.action == nil)
        #expect(result.action.inverse == .apply(.moveToInbox))
    }

    @Test func undoSkipsWhatWasRefused() async throws {
        let (app, engine) = await app(["a", "b"], unread: ["a", "b"])
        engine.state.withLock { $0.manyOutcomes["b"] = .failed(reason: "No") }
        let result = try #require(await app.runBulk(.apply(.markRead), on: [id("a"), id("b")]))
        engine.state.withLock { $0.manyOutcomes = [:] }
        await app.undoBulk(result)
        #expect(manyCalls(engine).last == "applyMany a markUnread")
        #expect(app.listings[Self.inbox]?.threads.allSatisfy(\.isUnread) == true)
    }

    @Test func anUndoTheServerRefusesTakesThemOutAgain() async throws {
        let (app, engine) = await app(["a", "b"])
        let result = try #require(await app.runBulk(.apply(.trash), on: [id("a"), id("b")]))
        engine.state.withLock { $0.manyOutcomes["a"] = .failed(reason: "No") }
        await app.undoBulk(result)
        #expect(listed(app) == ["b"])
        #expect(app.toast?.text == "1 undone. 1 couldn’t be changed: No")
    }

    @Test func moveLabelsFirstThenLeavesTheInboxAndUndoGoesBack() async throws {
        let (app, engine) = await app(["a", "b", "c"])
        let label = MailLabel(id: "L1", name: "Receipts", index: 0, color: nil)
        let result = try #require(await app.runBulk(.move(label, leavesInbox: true), on: [id("a"), id("b")]))
        #expect(manyCalls(engine) == ["relabelMany a,b +[\"L1\"] -[]", "applyMany a,b done"])
        #expect(listed(app) == ["c"])
        #expect(app.toast?.text == "2 moved to “Receipts”")
        await app.undoBulk(result)
        #expect(manyCalls(engine).suffix(2) == ["applyMany a,b moveToInbox", "relabelMany a,b +[] -[\"L1\"]"])
        #expect(listed(app) == ["a", "b", "c"])
        #expect(app.listings[Self.inbox]?.threads.allSatisfy { !$0.labels.contains("Receipts") } == true)
    }

    @Test func aThreadTheLabelRefusedIsNotArchived() async throws {
        let (app, engine) = await app(["a", "b"])
        engine.state.withLock { $0.manyOutcomes["a"] = .failed(reason: "No") }
        let label = MailLabel(id: "L1", name: "Receipts", index: 0, color: nil)
        await app.runBulk(.move(label, leavesInbox: true), on: [id("a"), id("b")])
        // relabelMany refused a, so done goes out for b alone (b's outcome is FakeEngine's).
        #expect(manyCalls(engine).last == "applyMany b done")
        #expect(listed(app) == ["a"])
    }

    @Test func restoringFromTrashLeavesTrashOnly() async throws {
        let (app, engine) = await app([])
        let trash = ListingKey(account: "g1", mailbox: .trash)
        let thread = Nimbra.MailThread(row: Fixture.row("t"), account: "g1")
        let starred = ListingKey(account: "g1", mailbox: .starred)
        app.listings[trash] = Listing(threads: [thread])
        app.listings[starred] = Listing(threads: [thread])
        await app.runBulk(.restore(.untrash, from: .trash), on: [id("t")])
        #expect(manyCalls(engine) == ["applyMany t untrash"])
        #expect(listed(app, trash).isEmpty)
        #expect(listed(app, starred) == ["t"])
        #expect(app.toast?.text == "1 restored")
    }

    // MARK: Stop

    @Test(.timeLimit(.minutes(1)))
    func cancelStopsWhatHasNotGoneOutAndSendsNothingBack() async throws {
        let (app, engine) = await app(["a", "b", "c", "d", "e"])
        let (gate, started) = held(engine)
        app.bulkBatchSize = 2
        let running = Task { await app.runBulk(.apply(.trash), on: ["a", "b", "c", "d", "e"].map { id($0) }) }
        for await _ in started { break }
        // The rows left at once; the toast runs, with Stop.
        #expect(listed(app).isEmpty)
        #expect(app.toast?.text == "Moving 5 to trash…")
        #expect(app.toast?.progress == 0)
        let cancel = try #require(app.toast?.cancel)
        await app.run(cancel)
        #expect(app.toast?.cancel == nil)
        // Undo keeps its words while the job winds down.
        #expect(app.toast.map { $0.title(of: .undo(UUID())).key } == "toast-undo-all")
        engine.state.withLock { $0.manyGate = nil }
        gate.signal()

        let result = try #require(await running.value)
        #expect(result.went.map(\.id.thread) == ["a", "b"])
        #expect(result.stopped.map(\.id.thread) == ["c", "d", "e"])
        // Only the batch already out was sent; no inverse for it.
        #expect(manyCalls(engine) == ["applyMany a,b trash"])
        #expect(listed(app) == ["c", "d", "e"])
        #expect(app.toast?.text == "2 moved to trash. 3 stopped before they went out")
        // Undo stays the way to reverse what went.
        #expect(app.toast?.action != nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func undoWhileRunningStopsThenReversesWhatWent() async throws {
        let (app, engine) = await app(["a", "b", "c", "d"])
        let (gate, started) = held(engine)
        app.bulkBatchSize = 2
        let running = Task { await app.runBulk(.apply(.done), on: ["a", "b", "c", "d"].map { id($0) }) }
        for await _ in started { break }
        let undo = try #require(app.toast?.action)
        let undoing = Task { await app.run(undo) }
        // Let the Undo ask to stop before the batch comes back.
        while app.bulkStops.isEmpty { await Task.yield() }
        engine.state.withLock { $0.manyGate = nil }
        gate.signal()
        _ = await running.value
        await undoing.value

        #expect(manyCalls(engine) == ["applyMany a,b done", "applyMany a,b moveToInbox"])
        #expect(listed(app) == ["a", "b", "c", "d"])
        #expect(app.toast?.text == "Undone")
    }

    @Test func stopAndUndoReadDifferentlyInEveryLanguage() throws {
        let running = Toast(icon: .trash, text: "", duration: nil, progress: 0)
        let stop = running.title(of: .cancel(UUID())).key
        let undo = running.title(of: .undo(UUID())).key
        #expect(Toast(icon: .trash, text: "").title(of: .undo(UUID())).key == "Undo")
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        #expect(languages.contains("fr"))
        for language in languages {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            let words = [stop, undo].map { bundle.localizedString(forKey: $0, value: "missing", table: nil) }
            #expect(!words.contains("missing"), "\(language)")
            #expect(words[0] != words[1], "\(language)")
        }
    }

    @Test func jobsRunOneAfterAnother() async {
        let (app, engine) = await app(["a", "b"])
        async let first: BulkResult? = app.runBulk(.apply(.star), on: [id("a")])
        async let second: BulkResult? = app.runBulk(.apply(.markRead), on: [id("b")])
        _ = await (first, second)
        #expect(Set(manyCalls(engine)) == ["applyMany a star", "applyMany b markRead"])
        #expect(app.bulkRuns.isEmpty)
    }

    // MARK: Delete forever

    @Test func deleteForeverManyPutsBackWhatWasRefused() async {
        let (app, engine) = await app([])
        let trash = ListingKey(account: "g1", mailbox: .trash)
        app.listings[trash] = Listing(threads: ["a", "b"].map { Nimbra.MailThread(row: Fixture.row($0), account: "g1") })
        engine.fail("deleteThread", with: .Failed(message: "No."))
        #expect(await app.deleteForever([id("a"), id("b")]) == .deleted)
        #expect(listed(app, trash) == ["a"])
        #expect(app.toast?.text == "1 deleted forever. 1 couldn’t be changed: No")
    }

    @Test func deleteForeverManyAsksForFullAccessFirst() async {
        let (app, engine) = await app([])
        let trash = ListingKey(account: "g1", mailbox: .trash)
        app.listings[trash] = Listing(threads: ["a", "b"].map { Nimbra.MailThread(row: Fixture.row($0), account: "g1") })
        engine.fail("deleteThread", with: .NeedsFullAccess)
        #expect(await app.deleteForever([id("a"), id("b")]) == .needsFullAccess)
        #expect(listed(app, trash) == ["a", "b"])
    }
}
