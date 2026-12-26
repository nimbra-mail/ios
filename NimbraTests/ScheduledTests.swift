import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The Scheduled list: what it lists, and Send now, Change time and Cancel schedule, none of
/// which may send a message twice or lose it. No network.
@MainActor
struct ScheduledTests {
    private static let soon: Int64 = 1_800_000_900_000
    private static let later: Int64 = 1_800_003_600_000

    // MARK: The list

    @Test func itListsAnAccountsAndTheSpacesSoonestFirst() async {
        let (app, _) = await started()
        app.scheduledSends = [
            "g1": [Self.send("a", at: 30), Self.send("b", at: 10)],
            "i1": [Self.send("a", at: 20)],
        ]
        #expect(app.scheduled(in: "g1").map(\.send.draftId) == ["b", "a"])
        #expect(app.scheduledInSpace.map(\.account) == ["g1", "i1", "g1"])
        // Two accounts' drafts may have the same id.
        #expect(Set(app.scheduledInSpace.map(\.id)).count == 3)
    }

    // MARK: Change time

    @Test func changeTimeMovesItAndListsItOnce() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        #expect(await app.reschedule(item, to: Date(milliseconds: Self.later)))
        #expect(listed(engine) == [Self.send("d1", at: Self.later)])
        #expect(app.scheduledSends["g1"] == [Self.send("d1", at: Self.later)])
        #expect(app.toast?.text.hasPrefix("Rescheduled for") == true)
        #expect(app.changingScheduled.isEmpty)
    }

    /// On an IMAP account the draft saved again is another one.
    @Test func aDraftSavedAsAnotherIsNotLeftOnTheListToGoTwice() async throws {
        let (app, engine) = await started { $0.savedAgainAs = "d2" }
        let item = try first(app)
        #expect(await app.reschedule(item, to: Date(milliseconds: Self.later)))
        #expect(listed(engine) == [Self.send("d2", at: Self.later)])
    }

    @Test func oneThatCannotBeMovedKeepsItsTime() async throws {
        let (app, engine) = await started()
        engine.fail("scheduleSend", with: .Offline)
        let item = try first(app)
        #expect(!(await app.reschedule(item, to: Date(milliseconds: Self.later))))
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
        #expect(!engine.calls.contains { $0.hasPrefix("cancelScheduled") })
    }

    @Test func aPastTimeIsRefused() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        #expect(!(await app.reschedule(item, to: Date(milliseconds: 1_799_999_999_000))))
        #expect(listed(engine) == [Self.send("d1", at: Self.soon)])
    }

    @Test func oneSentMeanwhileIsNotScheduledAgain() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        engine.state.withLock { $0.scheduled = [] }
        #expect(!(await app.reschedule(item, to: Date(milliseconds: Self.later))))
        await app.sendScheduledNow(item)
        #expect(app.toast?.text == "It is no longer scheduled.")
        #expect(app.scheduledSends["g1"]?.isEmpty == true)
        #expect(!engine.calls.contains { $0.hasPrefix("schedule ") || $0.hasPrefix("sendDue") })
    }

    @Test func oneWhoseDraftIsGoneIsNotWrittenAgain() async throws {
        let (app, engine) = await started { $0.draft = nil }
        let item = try first(app)
        #expect(!(await app.reschedule(item, to: Date(milliseconds: Self.later))))
        #expect(listed(engine).isEmpty)
        #expect(app.toast?.text == "“Lunch” is no longer in Drafts: check Sent to see if it went out.")
        #expect(!engine.calls.contains { $0.hasPrefix("schedule ") })
    }

    // MARK: Send now

    @Test func sendNowSendsItOnceFromTheList() async throws {
        let (app, engine) = await started { state in
            state.savedAgainAs = "d2"
            state.dueReports = [ScheduledReport(draftId: "d2", subject: "Lunch", outcome: .sent(sentCopy: .providerManaged))]
        }
        let item = try first(app)
        await app.sendScheduledNow(item)
        #expect(listed(engine).isEmpty)
        #expect(app.toast?.text == "A scheduled message was sent.")
        #expect(engine.calls.filter { $0 == "sendDue g1" }.count == 1)
        // Never as a message of its own.
        #expect(!engine.calls.contains { $0.hasPrefix("queueSend") })
    }

    @Test func aSecondTapSendsNothingMore() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        async let one: Void = app.sendScheduledNow(item)
        async let two: Void = app.sendScheduledNow(item)
        _ = await (one, two)
        #expect(engine.calls.filter { $0 == "sendDue g1" }.count == 1)
    }

    @Test func oneTheServerRefusesStaysScheduled() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        await app.sendScheduledNow(item)
        #expect(listed(engine).map(\.draftId) == ["d1"])
        #expect(app.toast?.text == "“Lunch” was not sent. It stays scheduled.")
    }

    @Test func oneThatMayHaveGoneIsNotSentAgain() async throws {
        let (app, engine) = await started { state in
            state.dueReports = [ScheduledReport(draftId: "d1", subject: "Lunch", outcome: .unknown)]
        }
        let item = try first(app)
        await app.sendScheduledNow(item)
        #expect(listed(engine).isEmpty)
        #expect(app.toast?.text == "“Lunch” may already be sent: check Sent before sending it again. It is in Drafts.")
    }

    // MARK: Cancel schedule

    @Test func cancelLeavesItInDrafts() async throws {
        let (app, engine) = await started()
        let item = try first(app)
        await app.cancelScheduled(item.send, account: "g1")
        #expect(listed(engine).isEmpty)
        #expect(app.toast?.text == "Schedule cancelled. It is in Drafts.")
        #expect(!engine.calls.contains { $0.hasPrefix("deleteDraft") })
    }

    @Test func cancelDoesNotClaimWhatWasAlreadySent() async throws {
        let (app, engine) = await started()
        let send = try first(app).send
        engine.state.withLock { $0.scheduled = [] }
        await app.cancelScheduled(send, account: "g1")
        #expect(app.toast?.text == "It is no longer scheduled.")
        #expect(!engine.calls.contains { $0.hasPrefix("cancelScheduled") })
    }

    // MARK: Clearing kept mail

    @Test func clearingKeptMailKeepsWhatWasAskedFor() async {
        let (app, engine) = await started { state in
            state.waiting["g1"] = 2
            state.snoozed["g1"] = [Fixture.snoozed("s1", at: Self.later)]
        }
        await app.loadPendingWork("g1")
        await app.loadSnoozed("g1")
        let snoozed = app.snoozedThreads["g1"]?.map(\.id)
        #expect(snoozed?.isEmpty == false)

        await app.clearAccountMail("g1")
        await app.clearKeptMail()
        #expect(app.scheduledSends["g1"]?.map(\.draftId) == ["d1"])
        #expect(app.waitingMessages["g1"] == 2)
        #expect(app.snoozedThreads["g1"]?.map(\.id) == snoozed)
        #expect(listed(engine).map(\.draftId) == ["d1"])
    }

    // MARK: Fixtures

    private static func send(_ draft: String, at ms: Int64) -> ScheduledSend {
        ScheduledSend(draftId: draft, atMs: ms, subject: "Lunch")
    }

    private func first(_ app: AppModel) throws -> ScheduledItem {
        try #require(app.scheduled(in: "g1").first)
    }

    private func listed(_ engine: FakeEngine) -> [ScheduledSend] {
        engine.state.withLock { $0.scheduled }
    }

    /// One message scheduled for `soon`, a quarter of an hour after the clock's now.
    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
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
        app.clock = TestClock().clock
        await app.start()
        await app.loadScheduled("g1")
        return (app, engine)
    }
}
