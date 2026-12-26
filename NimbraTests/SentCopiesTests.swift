import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Sent copies an IMAP account kept and filed later (`fileSentCopies`), the note after
/// sending when a copy is not in Sent yet, and scheduled messages whose server never
/// answered (`sendDueWithReport`). No network.
@MainActor
struct SentCopiesTests {
    // MARK: Scheduled messages that may have gone

    @Test func aScheduledMessageWhoseAnswerNeverCameIsToldOnceAndNotSentAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.scheduled = [ScheduledSend(draftId: "d1", atMs: 0, subject: "Contract")]
            state.dueReports = [ScheduledReport(draftId: "d1", subject: "Contract", outcome: .unknown)]
        }
        let app = await started(engine)

        await app.catchUpOutbox()
        #expect(app.toast?.text == "“Contract” may already be sent: check Sent before sending it again. It is in Drafts.")
        #expect(app.toast?.icon == .alert)
        // Off the Send later list: its draft stays in Drafts.
        #expect(app.scheduledSends["g1", default: []].isEmpty)

        app.dismissToast()
        await app.catchUpOutbox()
        #expect(app.toast == nil)
        #expect(engine.calls.filter { $0 == "sendDue g1" }.count == 2)
        // Nothing sends it again.
        #expect(!engine.calls.contains { $0.hasPrefix("queueSend") })
        #expect(engine.state.withLock { $0.sends.isEmpty })
    }

    @Test func aScheduledMessageThatWentIsSaidAsBefore() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.scheduled = [ScheduledSend(draftId: "d1", atMs: 0, subject: "Contract")]
            state.dueReports = [ScheduledReport(draftId: "d1", subject: "Contract", outcome: .sent(sentCopy: .providerManaged))]
        }
        let app = await started(engine)
        await app.catchUpOutbox()
        #expect(app.toast?.text == "A scheduled message was sent.")
        #expect(app.toast?.icon == .send)
    }

    @Test func aScheduledMessageWhoseDraftIsGoneIsNotSaidToBeSent() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.scheduled = [ScheduledSend(draftId: "d1", atMs: 0, subject: "Contract")]
            state.dueReports = [ScheduledReport(draftId: "d1", subject: "Contract", outcome: .gone)]
        }
        let app = await started(engine)
        await app.catchUpOutbox()
        #expect(app.toast?.text == "“Contract” is no longer in Drafts: check Sent to see if it went out.")
        #expect(app.toast?.icon == .alert)
        #expect(app.scheduledSends["g1", default: []].isEmpty)
    }

    /// One toast: a second would take the first one's place.
    @Test func aMixOfOutcomesIsSaidTogetherAndCountsOnlyWhatWasSent() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.dueReports = [
                ScheduledReport(draftId: "a", subject: "Lunch", outcome: .sent(sentCopy: .providerManaged)),
                ScheduledReport(draftId: "b", subject: "Contract", outcome: .gone),
                ScheduledReport(draftId: "c", subject: "Invoice", outcome: .unknown),
                ScheduledReport(draftId: "d", subject: "Dinner", outcome: .sent(sentCopy: .providerManaged)),
            ]
        }
        let app = await started(engine)
        await app.catchUpOutbox()
        #expect(app.toast?.icon == .alert)
        #expect(app.toast?.text == [
            "“Contract” is no longer in Drafts: check Sent to see if it went out.",
            "“Invoice” may already be sent: check Sent before sending it again. It is in Drafts.",
            "2 scheduled messages were sent.",
        ].joined(separator: " "))
    }

    @Test func severalScheduledMessagesThatMayHaveGoneAreToldTogether() {
        let reports = ["a", "b"].map { ScheduledReport(draftId: $0, subject: $0, outcome: .unknown) }
        #expect(AppModel.maybeSentScheduled(reports)
            == "2 scheduled messages may already be sent: check Sent before sending them again. They are in Drafts.")
    }

    // MARK: The note after sending

    @Test func aCopyKeptForLaterAddsAQuietNote() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.sentCopy = .savedLocally }
        let app = await started(engine, undo: 0)
        await app.send(writing(app))
        #expect(app.toast?.text == "Message sent. Nimbra keeps a copy and files it in Sent when the server allows it.")
        #expect(app.toast?.icon == .send)
    }

    @Test func anUnconfirmedCopyAddsItsNote() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.sentCopy = .unconfirmed }
        let app = await started(engine, undo: 0)
        await app.send(writing(app))
        #expect(app.toast?.text == "Message sent. Nimbra could not check that Sent has a copy.")
    }

    @Test func aCopyInSentAddsNothing() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.sentCopy = .confirmed }
        let app = await started(engine, undo: 0)
        await app.send(writing(app))
        #expect(app.toast?.text == "Message sent.")
    }

    @Test func theCatchUpSaysWhatBecameOfTheCopy() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.waiting["g1"] = 1
            state.catchUp = CatchUpResult(changes: 0, sent: 1, movedToDrafts: [], done: true, sentCopy: .savedLocally)
        }
        let app = await started(engine)
        await app.catchUpOutbox()
        #expect(app.toast?.text
            == "Back online. The waiting message was sent. Nimbra keeps a copy and files it in Sent when the server allows it.")
    }

    // MARK: Filing the kept copies

    @Test func aMailCheckFilesTheKeptCopiesAtMostEveryFewMinutes() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let clock = TestClock()
        // Listing the inbox at launch is a mail check.
        let app = await started(engine, clock: clock)
        #expect(await eventually { filings(engine, "i1") == 1 && !app.filingSentCopies.contains("i1") })

        await app.refreshInbox()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(filings(engine, "i1") == 1)

        clock.advance(by: .seconds(5 * 60))
        await app.refreshInbox()
        #expect(await eventually { filings(engine, "i1") == 2 })
    }

    @Test func aGmailAccountFilesItsOwn() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await started(engine)
        await app.refreshInbox()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(filings(engine, "g1") == 0)
    }

    @Test func openingSentFilesNowAndListsItAgain() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = await started(engine)
        #expect(await eventually { filings(engine, "i1") == 1 && !app.filingSentCopies.contains("i1") })
        engine.state.withLock { $0.filedCopies["i1"] = .confirmed }

        // Within the few minutes after the check: opening Sent files them all the same.
        let refreshes = { engine.calls.filter { $0 == "refresh i1" }.count }
        let before = refreshes()
        let sent = ListingKey(account: "i1", mailbox: .sent)
        await app.showListing(sent)
        #expect(filings(engine, "i1") == 2)
        // Listed on opening, then again once the copies were filed.
        #expect(refreshes() == before + 2)
    }

    // MARK: Helpers

    private func started(_ engine: FakeEngine, undo: UInt32 = 10, clock: TestClock = TestClock()) async -> AppModel {
        engine.state.withLock {
            $0.undoSendSeconds = undo
            $0.now = clock.now.milliseconds
        }
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        return app
    }

    private func writing(_ app: AppModel) -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.to = ["ana@example.com"]
        composer.subject = "Lunch"
        composer.text = "Friday?"
        app.presentedComposer = composer
        return composer
    }

    private func filings(_ engine: FakeEngine, _ account: String) -> Int {
        engine.calls.filter { $0 == "fileSentCopies \(account)" }.count
    }
}
