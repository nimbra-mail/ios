import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A Send later message opened in Compose: it keeps its time through every save, never goes
/// while it is written, and is off the list once it is sent, deleted or written from another
/// account, or as soon as it cannot go as it is. No network.
@MainActor
struct ScheduledWritingTests {
    private static let soon: Int64 = 1_800_000_900_000
    private static let past: Int64 = 1_799_999_990_000

    // MARK: Opening

    @Test func aTapOpensItWithItsTimeAndLeavesItOnTheList() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        #expect(composer.draftID == "d1")
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        #expect(app.changingScheduled.isEmpty)
    }

    @Test func itsRowInDraftsOpensItTheSame() async throws {
        let (app, engine) = await started()
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t1"))
        let composer = try #require(app.composer)
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))
        #expect(composer.listedAs == MailThread.ID(account: "g1", thread: "t1"))
        #expect(listed(engine).count == 1)
    }

    @Test func oneSentMeanwhileIsNotOpened() async throws {
        let (app, engine) = await started()
        let item = try #require(app.scheduled(in: "g1").first)
        engine.state.withLock { $0.scheduled = [] }
        await app.openScheduled(item)
        #expect(app.composer == nil)
        #expect(app.toast?.text == "It is no longer scheduled.")
        #expect(app.scheduled(in: "g1").isEmpty)
    }

    // MARK: Saving

    /// On an IMAP account the draft saved again is another one.
    @Test func aSaveKeepsItsTimeAndListsItOnce() async throws {
        let (app, engine) = await started { $0.savedAgainAs = "d2" }
        let composer = try await opened(app)
        edit(composer)
        await app.saveDraft(composer)
        #expect(listed(engine) == [Self.send("d2", at: Self.soon)])
        #expect(composer.draftID == "d2")
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))
        #expect(!composer.isDirty)
        #expect(!engine.calls.contains { $0.hasPrefix("saveDraft") })
        #expect(app.scheduledPreviews[ScheduledItem.ID(account: "g1", draft: "d2")]?.snippet == "At one?")
    }

    @Test func closedWithNoOneToSendItToItIsADraftAndSaysSo() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        composer.to = []
        composer.changed()
        engine.fail("scheduleSend", with: Self.noOne)
        app.close(composer)
        #expect(await eventually { app.toast?.text == "“Lunch” was not scheduled. It is in Drafts." })
        #expect(listed(engine).isEmpty)
        #expect(composer.scheduledFor == nil)
        #expect(engine.state.withLock { $0.savedDrafts.count } == 1)
    }

    /// The engine's save takes a schedule along to the draft it makes: off first, then saved.
    @Test func whatIsRefusedLeavesTheListBeforeItIsSaved() async throws {
        let (app, engine) = await started { state in
            state.savedAgainAs = "d2"
            state.savesMoveSchedule = true
        }
        let composer = try await opened(app)
        edit(composer)
        engine.fail("scheduleSend", with: .Invalid(message: "It is too large."))
        await app.saveDraft(composer)
        #expect(listed(engine).isEmpty)
        #expect(composer.draftID == "d2")
        #expect(composer.schedule == .off)
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))
        #expect(before("cancelScheduled d1", "saveDraft g1 d1", in: engine))
    }

    // MARK: Someone taken out

    /// Every step after it left the list fails, as if Nimbra was closed there.
    @Test func someoneTakenOutGetsNothingWhateverComesNext() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        engine.fail("scheduleSend", with: .Offline, times: 9)
        engine.fail("saveDraft", with: .Offline, times: 9)
        composer.to = []
        app.composerChanged(composer)
        // At once: the clock stands still.
        #expect(await eventually { listed(engine).isEmpty && !composer.isSaving })
        #expect(composer.schedule == .off)
        #expect(composer.isDirty)
    }

    @Test func oneOfTwoTakenOutLeavesTheListFirstAndGoesBackWithoutThem() async throws {
        let (app, engine) = await started { state in
            state.draft?.to = "ben@example.com, Ana <Ana@example.com>"
        }
        let composer = try await opened(app)
        composer.to.removeAll { $0.lowercased() == "ana@example.com" }
        app.composerChanged(composer)
        #expect(await eventually { !composer.isDirty && !composer.isSaving })
        #expect(before("cancelScheduled d1", "schedule \(Self.soon)", in: engine))
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        #expect(engine.state.withLock { $0.queued.last?.message.to } == "ben@example.com")
        #expect(composer.schedule == .listed)
    }

    /// The save that is out has them still: the old version comes off without waiting for it,
    /// and what it schedules comes off as it is done.
    @Test func oneTakenOutDuringASaveIsOffWhateverThatSaveSchedules() async throws {
        let gate = DispatchSemaphore(value: 0)
        let (starts, starting) = AsyncStream.makeStream(of: String.self)
        let (app, engine) = await started { $0.draft?.cc = "ana@example.com" }
        let composer = try await opened(app)
        engine.state.withLock { state in
            state.saveGate = gate
            state.saveStarted = starting
        }
        edit(composer)
        let saving = Task { await app.saveDraft(composer) }
        for await _ in starts { break }

        composer.cc = []
        app.composerChanged(composer)
        #expect(await eventually { listed(engine).isEmpty })
        engine.state.withLock { $0.saveGate = nil }
        gate.signal()
        await saving.value
        #expect(await eventually { !composer.isDirty && !composer.isSaving })
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        #expect(engine.state.withLock { $0.queued.map(\.message.cc) } == ["ana@example.com", ""])
        // The old version, then what the save that was out listed.
        #expect(engine.calls.filter { $0 == "cancelScheduled d1" }.count == 2)
    }

    @Test func movedToBccCountsAsTakenOutAndAddedDoesNot() async throws {
        let (app, _) = await started()
        let composer = try await opened(app)
        composer.cc = ["ana@example.com"]
        #expect(!composer.dropsSomeone)
        composer.to = []
        composer.bcc = ["ben@example.com"]
        #expect(composer.dropsSomeone)
    }

    @Test func sendLaterAgainWithoutSomeoneTakesTheOldOneOffFirst() async throws {
        let (app, engine) = await started { $0.draft?.cc = "ana@example.com" }
        let composer = try await opened(app)
        composer.cc = []
        composer.changed()
        let later = Self.soon + 60_000
        #expect(await app.scheduleSend(composer, at: Date(milliseconds: later)))
        #expect(before("cancelScheduled d1", "schedule \(later)", in: engine))
        #expect(listed(engine) == [Self.send("d1", at: later)])
    }

    @Test func emptiedAndClosedItIsOffToo() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        composer.to = []
        composer.subject = ""
        composer.written = ""
        composer.text = ""
        composer.changed()
        app.close(composer)
        #expect(await eventually { app.closingComposers.isEmpty })
        #expect(listed(engine).isEmpty)
    }

    @Test func anEmptiedMessageDoesNotGoAsItWas() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        composer.to = []
        composer.subject = ""
        composer.written = ""
        composer.text = ""
        composer.changed()
        engine.fail("scheduleSend", with: Self.noOne)
        await app.saveDraft(composer)
        #expect(listed(engine).isEmpty)
    }

    @Test func putRightBeforeItsTimeItIsScheduledAgain() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        try await takeEveryoneOut(of: composer, app, engine)
        #expect(composer.schedule == .off)
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))

        composer.to = ["mira@example.com"]
        composer.changed()
        await app.saveDraft(composer)
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        #expect(composer.schedule == .listed)
        #expect(composer.notice == nil)
    }

    @Test func putRightAfterItsTimeItStaysADraftAndSaysSo() async throws {
        let clock = TestClock()
        let (app, engine) = await started(clock: clock)
        let composer = try await opened(app)
        try await takeEveryoneOut(of: composer, app, engine)
        clock.advance(by: .seconds(1000))

        composer.to = ["mira@example.com"]
        composer.changed()
        await app.saveDraft(composer)
        #expect(listed(engine).isEmpty)
        #expect(composer.scheduledFor == nil)
        #expect(!composer.isDirty)
        #expect(composer.notice == "It is no longer scheduled.")
    }

    @Test func whatCannotBeTakenOffIsSaidAndTriedAgain() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        engine.fail("cancelScheduled", with: .Failed(message: "Not saved."))
        composer.to = []
        composer.changed()
        await app.saveDraft(composer)
        #expect(composer.schedule == .stuck)
        #expect(composer.isDirty)
        #expect(listed(engine).count == 1)

        engine.fail("scheduleSend", with: Self.noOne)
        await app.saveDraft(composer)
        #expect(composer.schedule == .off)
        #expect(listed(engine).isEmpty)
    }

    /// Cancelled from the list while it was open: nothing puts it back.
    @Test func oneCancelledElsewhereIsNotPutBack() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        engine.state.withLock { $0.scheduled = [] }
        composer.to = ["mira@example.com"]
        composer.changed()
        await app.saveDraft(composer)
        #expect(listed(engine).isEmpty)
        #expect(composer.scheduledFor == nil)
        #expect(composer.notice == "It is no longer scheduled.")
    }

    // MARK: Due while it is written

    @Test func itNeverGoesWhileItIsWritten() async throws {
        let (app, engine) = await started { $0.scheduled = [Self.send("d1", at: Self.past)] }
        let composer = try await opened(app)
        let before = engine.calls.filter { $0 == "sendDue g1" }.count
        await app.catchUpOutbox()
        #expect(engine.calls.filter { $0 == "sendDue g1" }.count == before)
        // Another account's go all the same.
        #expect(engine.calls.contains("sendDue i1"))

        app.close(composer)
        #expect(await eventually { app.closingComposers.isEmpty })
        await app.catchUpOutbox()
        #expect(engine.calls.filter { $0 == "sendDue g1" }.count == before + 1)
    }

    // MARK: Off the list

    @Test func sendTakesItOffTheList() async throws {
        let (app, engine) = await started { $0.undoSendSeconds = 0 }
        let composer = try await opened(app)
        await app.send(composer)
        #expect(listed(engine).isEmpty)
        #expect(app.toast?.text == "Message sent.")
        #expect(engine.calls.filter { $0.hasPrefix("queueSend") } == ["queueSend g1 d1"])
    }

    @Test func whatCannotBeTakenOffIsNotSentToo() async throws {
        let (app, engine) = await started { $0.undoSendSeconds = 0 }
        let composer = try await opened(app)
        engine.fail("cancelScheduled", with: .Failed(message: "Not saved."))
        await app.send(composer)
        #expect(listed(engine).count == 1)
        #expect(app.outbox.isEmpty)
        #expect(engine.state.withLock { $0.sends.allSatisfy { $0.deliveries == 0 } })
        #expect(app.composer === composer)
        #expect(!composer.isSending)
    }

    @Test func whatTheEngineRefusesToSendGoesBackAtItsTime() async throws {
        let (app, engine) = await started { $0.undoSendSeconds = 0 }
        let composer = try await opened(app)
        engine.fail("queueSend", with: .Failed(message: "Not now."))
        await app.send(composer)
        #expect(app.composer === composer)
        #expect(app.outbox.isEmpty)
        #expect(composer.notice == "Not now.")
        #expect(composer.schedule == .listed)
        #expect(composer.scheduledFor == Date(milliseconds: Self.soon))
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        // Off the list before it was handed over: cut short there, it would not go twice.
        #expect(before("cancelScheduled d1", "queueSend g1 d1", in: engine))
    }

    @Test func sendLaterAgainMovesIt() async throws {
        let (app, engine) = await started { $0.savedAgainAs = "d2" }
        let composer = try await opened(app)
        #expect(await app.scheduleSend(composer, at: Date(milliseconds: Self.soon + 60_000)))
        #expect(listed(engine) == [Self.send("d2", at: Self.soon + 60_000)])
    }

    @Test func deletingItTakesItOffFirst() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        app.discard(composer)
        #expect(await eventually { engine.calls.contains("deleteDraft g1 d1") })
        #expect(listed(engine).isEmpty)
    }

    @Test func anotherFromTakesItOffAndSaysSo() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        await app.setFrom("i1", for: composer)
        #expect(composer.from == "i1")
        #expect(composer.scheduledFor == nil)
        #expect(engine.calls.contains("cancelScheduled d1"))
        #expect(composer.notice == "It is no longer scheduled.")
    }

    @Test func oneKeptOnDiskRemembersItsTime() async throws {
        let (app, _) = await started()
        let composer = try await opened(app)
        let again = HeldDraft(composer, id: UUID()).composer(alias: nil)
        #expect(again.draftID == "d1")
        #expect(again.scheduledFor == Date(milliseconds: Self.soon))
        #expect(again.schedule == .listed)
        #expect(again.scheduledTo == ["to:ben@example.com"])

        composer.schedule = .off
        #expect(HeldDraft(composer, id: UUID()).composer(alias: nil).schedule == .off)
    }

    // MARK: What a row says

    @Test func aRowSaysWhoItIsToByName() async throws {
        let (app, _) = await started { state in
            state.contacts = [NimbraCore.Person(name: "Ben Aho", address: "ben@example.com")]
        }
        await app.loadScheduledPreviews(ScheduledList(account: "g1"))
        let preview = try #require(app.scheduledPreviews[ScheduledItem.ID(account: "g1", draft: "d1")])
        #expect(preview.people.map(\.name) == ["Ben Aho"])
        #expect(preview.snippet == "At noon?")
    }

    @Test func aCommaInANameEndsNoAddress() {
        let people = Recipients.people("\"Kovač, Mira\" <mira@example.com>, ben@example.com; Ana <ana@example.com>")
        #expect(people.map(\.name) == ["Kovač, Mira", "ben@example.com", "Ana"])
        #expect(people.map(\.email) == ["mira@example.com", "ben@example.com", "ana@example.com"])
        #expect(Recipients.people("").isEmpty)
    }

    @Test func theListIsGroupedByDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = Date(milliseconds: 1_800_000_000_000)
        let hours: [Int64] = [1, 2, 24, 72]
        let items = hours.map { hour in
            ScheduledItem(account: "g1", send: Self.send("d\(hour)", at: 1_800_000_000_000 + hour * 3_600_000))
        }
        let groups = ScheduledGroup.group(items, calendar: calendar)
        #expect(groups.map(\.items.count) == [2, 1, 1])
        #expect(groups[0].title(now: now, calendar: calendar) == "TODAY")
        #expect(groups[1].title(now: now, calendar: calendar) == "TOMORROW")
    }

    // MARK: Fixtures

    private static func send(_ draft: String, at ms: Int64) -> ScheduledSend {
        ScheduledSend(draftId: draft, atMs: ms, subject: "Lunch")
    }

    private func listed(_ engine: FakeEngine) -> [ScheduledSend] {
        engine.state.withLock { $0.scheduled }
    }

    private func opened(_ app: AppModel) async throws -> Composer {
        let item = try #require(app.scheduled(in: "g1").first)
        await app.openScheduled(item)
        return try #require(app.composer)
    }

    private static let noOne = NimbraError.Invalid(message: "Add someone to send it to.")

    private func takeEveryoneOut(of composer: Composer, _ app: AppModel, _ engine: FakeEngine) async throws {
        composer.to = []
        composer.changed()
        engine.fail("scheduleSend", with: Self.noOne)
        await app.saveDraft(composer)
        try #require(listed(engine).isEmpty)
        try #require(!composer.isDirty)
    }

    /// Whether the engine was asked for `first`, and only then for `second`.
    private func before(_ first: String, _ second: String, in engine: FakeEngine) -> Bool {
        let calls = engine.calls
        guard let one = calls.firstIndex(of: first), let other = calls.firstIndex(of: second) else { return false }
        return one < other
    }

    private func edit(_ composer: Composer) {
        composer.written = "<div>At one?</div>"
        composer.text = "At one?"
        composer.changed()
    }

    /// One message on the list, a quarter of an hour after the clock's now.
    private func started(clock: TestClock = TestClock(), _ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.scheduled = [Self.send("d1", at: Self.soon)]
            state.draft = DraftMessage(
                id: "d1", threadId: "t1", to: "ben@example.com", cc: "", bcc: "", subject: "Lunch", body: "At noon?", quoted: nil,
                html: "<div>At noon?</div>", attachments: [], reply: nil, from: nil, protection: nil
            )
            setUp(&state)
        }
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        await app.loadScheduled("g1")
        return (app, engine)
    }
}
