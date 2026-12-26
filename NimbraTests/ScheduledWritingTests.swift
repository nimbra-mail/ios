import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A Send later message opened in Compose: it keeps its time through every save, never goes
/// while it is written, and is off the list once it is sent, deleted or written from another
/// account. No network.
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

    @Test func closedWithNoOneToSendItToItIsADraftAgainAndSaysSo() async throws {
        let (app, engine) = await started()
        let composer = try await opened(app)
        composer.to = []
        edit(composer)
        engine.fail("scheduleSend", with: .Invalid(message: "Add someone to send it to."))
        // While it is written its time stands: someone may still be added.
        await app.saveDraft(composer)
        #expect(composer.isDirty)
        #expect(listed(engine).count == 1)

        engine.fail("scheduleSend", with: .Invalid(message: "Add someone to send it to."))
        app.close(composer)
        #expect(await eventually { listed(engine).isEmpty })
        #expect(await eventually { app.toast?.text == "“Lunch” was not scheduled. It is in Drafts." })
        #expect(engine.state.withLock { $0.savedDrafts.count } == 1)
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

    private func edit(_ composer: Composer) {
        composer.written = "<div>At one?</div>"
        composer.text = "At one?"
        composer.changed()
    }

    /// One message on the list, a quarter of an hour after the clock's now.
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
