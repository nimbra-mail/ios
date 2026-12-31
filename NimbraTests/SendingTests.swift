import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Sending: the undo time on a test clock, what `deliver` says, waiting for the
/// connection and catching up, Send later. No network.
@MainActor
struct SendingTests {
    @Test func aSentMessageIsHeldForTheUndoTimeThenDelivered() async throws {
        let (app, engine, clock) = await started()
        let composer = writing(app)
        let sending = Task { await app.send(composer) }

        #expect(await eventually { app.outbox.count == 1 })
        #expect(app.composer == nil)
        #expect(app.toast?.action == .undoSend(app.outbox[0].id))
        #expect(app.toast?.text == "Sending…")
        let send = try #require(engine.state.withLock { $0.sends.first })

        clock.advance(by: .seconds(9))
        try await Task.sleep(for: .milliseconds(30))
        #expect(send.deliveries == 0)

        clock.advance(by: .seconds(1))
        await sending.value
        #expect(send.deliveries == 1)
        #expect(app.outbox.isEmpty)
        #expect(app.toast?.text == "Message sent.")
    }

    @Test func undoBringsTheMessageBackAndNothingIsSent() async throws {
        let (app, engine, clock) = await started()
        let composer = writing(app)
        let sending = Task { await app.send(composer) }
        #expect(await eventually { app.outbox.count == 1 })
        let send = try #require(engine.state.withLock { $0.sends.first })

        clock.advance(by: .seconds(5))
        #expect(await app.undoSend(app.outbox[0].id))
        #expect(app.composer === composer)
        #expect(!composer.isSending)
        #expect(app.outbox.isEmpty)
        #expect(app.toast == nil)

        clock.advance(by: .seconds(10))
        await sending.value
        #expect(send.deliveries == 0)
        #expect(send.stage() == .over)
    }

    @Test func undoIsTooLateOnceItIsDelivered() async {
        let (app, _, clock) = await started()
        let sending = Task { await app.send(writing(app)) }
        #expect(await eventually { app.outbox.count == 1 })
        let id = app.outbox[0].id
        clock.advance(by: .seconds(10))
        await sending.value
        #expect(!(await app.undoSend(id)))
    }

    @Test func noUndoTimeSendsAtOnce() async throws {
        let (app, engine, _) = await started(undo: 0)
        await app.send(writing(app))
        let send = try #require(engine.state.withLock { $0.sends.first })
        #expect(send.deliveries == 1)
        #expect(app.toast?.text == "Message sent.")
    }

    @Test func whatTheEngineRefusesStaysInTheComposer() async {
        let (app, engine, _) = await started()
        let composer = Composer(kind: .new, from: "g1")
        app.presentedComposer = composer
        await app.send(composer)
        #expect(app.composer === composer)
        #expect(composer.notice == "Add someone to send it to.")
        #expect(!composer.isSending)
        #expect(engine.state.withLock { $0.sends.isEmpty })
    }

    @Test func offlineItWaitsAndGoesWithTheCatchUp() async {
        let (app, engine, _) = await started(undo: 0)
        engine.state.withLock { $0.outcomes = [.waitingForConnection] }
        await app.send(writing(app))
        #expect(engine.calls.contains("wait Lunch"))
        #expect(app.isOffline)
        #expect(app.waitingMessages["g1"] == 1)
        // A failed call alone is not shown as offline: the device still has a network.
        #expect(app.connectionSubtitle == "1 WAITING")
        app.hasNetwork = false
        #expect(app.connectionSubtitle == "OFFLINE · 1 WAITING")
        app.hasNetwork = true
        #expect(app.toast?.text == "You’re offline. It’s sent when you’re back.")
        #expect(app.toast?.icon == .wifiOff)

        engine.state.withLock { $0.catchUp = CatchUpResult(changes: 0, sent: 1, movedToDrafts: [], done: true) }
        await app.catchUpOutbox()
        #expect(engine.calls.contains("catchUp g1"))
        #expect(app.waitingMessages["g1"] == 0)
        #expect(!app.isOffline)
        #expect(app.connectionSubtitle == nil)
        #expect(app.toast?.text == "Back online. The waiting message was sent.")
    }

    @Test func aMessageThatMayHaveGoneIsNeverSentAgainBySelf() async {
        let (app, engine, _) = await started(undo: 0)
        engine.state.withLock { $0.outcomes = [.maybeSent(inDrafts: true)] }
        await app.send(writing(app))
        #expect(app.toast?.text == "“Lunch” may already be sent: check Sent before sending it again. It is in Drafts.")
        #expect(app.composer == nil)
    }

    @Test func aRefusedMessageComesBackToBeFixed() async {
        let (app, engine, _) = await started(undo: 0)
        engine.state.withLock { $0.outcomes = [.refused(message: "Mailbox full.")] }
        let composer = writing(app)
        await app.send(composer)
        #expect(app.composer === composer)
        #expect(composer.notice == "Not sent: Mailbox full.")
        #expect(!composer.isSending)
    }

    @Test func aSignedOutAccountKeepsItForLater() async {
        let (app, engine, _) = await started(undo: 0)
        engine.state.withLock { $0.outcomes = [.signedOut] }
        await app.send(writing(app))
        #expect(app.signedOut.contains("g1"))
        #expect(app.toast?.text.contains("signed out") == true)
    }

    @Test func whatAnEarlierRunLeftIsPickedUpOnce() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let left = SampleSend(account: "g1", message: message("Left"), deliverAtMs: 0) { .sent }
        engine.state.withLock {
            $0.unsent = UnsentReport(toSend: [left], movedToDrafts: [])
        }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        await app.catchUpOutbox()
        await app.catchUpOutbox()
        #expect(left.deliveries == 1)
        #expect(engine.calls.filter { $0 == "unsent g1" }.count == 1)
        #expect(app.toast?.text == "Sent “Left”, which was waiting.")
    }

    @Test func whatWentToDraftsIsSaid() {
        let moved = MovedToDrafts(subject: "Contract", why: .maybeSent, inDrafts: false)
        #expect(AppModel.leftBehind(moved) == "“Contract” may already be sent: check Sent before sending it again. It is kept on this iPhone.")
        #expect(AppModel.quoted("  ") == "A message")
        #expect(AppModel.quoted(String(repeating: "a", count: 50)).count == 42)
    }

    @Test func sendLaterKeepsTheDraftForItsTime() async {
        let (app, engine, clock) = await started()
        let composer = writing(app)
        let at = clock.now.addingTimeInterval(3600)
        #expect(await app.scheduleSend(composer, at: at))
        #expect(engine.calls.contains("schedule \(at.milliseconds)"))
        #expect(app.composer == nil)
        #expect(app.scheduledSends["g1"]?.map(\.subject) == ["Lunch"])

        let first = app.scheduledSends["g1"]![0]
        await app.cancelScheduled(first, account: "g1")
        #expect(app.scheduledSends["g1"]?.isEmpty == true)
        #expect(await app.outboxDeadline() == nil)
    }

    @Test func theOutboxDeadlineIsTheSoonestRetry() async {
        let (app, engine, clock) = await started()
        engine.state.withLock { $0.waiting["g1"] = 1 }
        #expect(await app.outboxDeadline() == clock.now.addingTimeInterval(15))
    }

    @Test func aToastsUndoRunsOnceAndGoesWithTheToast() async {
        let (app, _, clock) = await started()
        var undone = 0
        app.show(Toast(icon: .done, text: "Done."), undo: { undone += 1 })
        guard case .undo(let id) = app.toast?.action else {
            Issue.record("no undo")
            return
        }
        await app.run(.undo(id))
        await app.run(.undo(id))
        #expect(undone == 1)
        #expect(app.toast == nil)

        app.show(Toast(icon: .done, text: "Done."), undo: { undone += 1 })
        guard case .undo(let second) = app.toast?.action else { return }
        // Both toasts' timers wait on the clock.
        #expect(await eventually { clock.sleeping == 2 })
        clock.advance(by: .seconds(4))
        #expect(await eventually { app.toast == nil })
        await app.run(.undo(second))
        #expect(undone == 1)
    }

    // MARK: Undo send under another toast

    @Test func anotherToastLeavesUndoSendUpForItsWholeTime() async throws {
        let (app, engine, clock) = await started()
        let composer = writing(app)
        let sending = Task { await app.send(composer) }
        #expect(await eventually { app.outbox.count == 1 && clock.sleeping == 1 })
        let undoSend = Toast.Action.undoSend(app.outbox[0].id)
        let countdown = app.toast?.countdown

        clock.advance(by: .seconds(2))
        app.show(Toast(icon: .trash, text: "Moved to trash"), undo: {})
        #expect(app.windowToasts.map(\.text) == ["Moved to trash", "Sending…"])
        // A second one takes the first one's place, not the send's.
        app.show(Toast(icon: .done, text: "Done."), undo: {})
        #expect(app.windowToasts.map(\.text) == ["Done.", "Sending…"])
        #expect(await eventually { clock.sleeping == 3 })

        clock.advance(by: .seconds(4))
        #expect(await eventually { app.windowToasts.count == 1 })
        #expect(app.toast?.action == undoSend)
        // The time it has left, not a new one.
        #expect(app.toast?.countdown == countdown)

        await app.run(undoSend)
        #expect(app.composer === composer)
        #expect(app.windowToasts.isEmpty)
        clock.advance(by: .seconds(10))
        await sending.value
        #expect(engine.state.withLock { $0.sends.first }?.deliveries == 0)
    }

    @Test func eachOfTwoToastsUndoesItsOwn() async {
        for sendFirst in [true, false] {
            let (app, _, clock) = await started()
            let composer = writing(app)
            let sending = Task { await app.send(composer) }
            #expect(await eventually { app.outbox.count == 1 && clock.sleeping == 1 })
            let undoSend = Toast.Action.undoSend(app.outbox[0].id)
            var undone = 0
            app.show(Toast(icon: .trash, text: "Moved to trash"), undo: { undone += 1 })
            guard let undoTrash = app.toast?.action else {
                Issue.record("no undo")
                return
            }
            // The Undo key goes from the newest back.
            #expect(app.newestToastAction == undoTrash)

            await app.run(sendFirst ? undoSend : undoTrash)
            #expect(app.windowToasts.map(\.action) == [sendFirst ? undoTrash : undoSend])
            #expect(undone == (sendFirst ? 0 : 1))
            await app.run(sendFirst ? undoTrash : undoSend)
            #expect(app.windowToasts.isEmpty)
            #expect(undone == 1)
            #expect(app.composer === composer)
            clock.advance(by: .seconds(10))
            await sending.value
        }
    }

    @Test func twoSendsInARowCanBothBeTakenBack() async {
        let (app, engine, clock) = await started()
        let first = writing(app)
        let sendingFirst = Task { await app.send(first) }
        #expect(await eventually { app.outbox.count == 1 && clock.sleeping == 1 })
        clock.advance(by: .seconds(2))
        engine.state.withLock { $0.now = clock.now.milliseconds }
        let second = writing(app)
        let sendingSecond = Task { await app.send(second) }
        #expect(await eventually { app.outbox.count == 2 && clock.sleeping == 2 })
        let (one, two) = (Toast.Action.undoSend(app.outbox[0].id), Toast.Action.undoSend(app.outbox[1].id))
        #expect(app.windowToasts.map(\.action) == [two, one])

        // Two at most: the first waits, and is back once there is room.
        app.show(Toast(icon: .trash, text: "Moved to trash"), undo: {})
        #expect(app.windowToasts.map(\.text) == ["Moved to trash", "Sending…"])
        #expect(app.windowToasts.last?.action == two)
        await app.run(two)
        #expect(app.composer === second)
        #expect(app.windowToasts.last?.action == one)
        app.dismissToast()
        #expect(app.windowToasts.map(\.action) == [one])

        await app.run(one)
        #expect(app.composer === first)
        #expect(app.windowToasts.isEmpty)
        clock.advance(by: .seconds(10))
        await sendingFirst.value
        await sendingSecond.value
    }

    @Test func aMessageThatLeavesTakesItsUndoWithIt() async {
        let (app, engine, clock) = await started()
        let first = writing(app)
        let sendingFirst = Task { await app.send(first) }
        #expect(await eventually { app.outbox.count == 1 && clock.sleeping == 1 })
        clock.advance(by: .seconds(4))
        engine.state.withLock { $0.now = clock.now.milliseconds }
        let second = writing(app)
        let sendingSecond = Task { await app.send(second) }
        #expect(await eventually { app.outbox.count == 2 && clock.sleeping == 2 })
        let undoSecond = Toast.Action.undoSend(app.outbox[1].id)

        clock.advance(by: .seconds(6))
        await sendingFirst.value
        // The second can still be taken back, under what is said of the first.
        #expect(app.windowToasts.map(\.text) == ["Message sent.", "Sending…"])
        #expect(app.windowToasts.last?.action == undoSecond)

        clock.advance(by: .seconds(4))
        await sendingSecond.value
        #expect(app.windowToasts.map(\.text) == ["Message sent."])
    }

    // MARK: Done after reply or forward

    @Test func aSentReplyMarksItsConversationDoneWhenChosen() async throws {
        for chosen in [true, false] {
            let engine = FakeEngine(accounts: [Fixture.imap])
            let clock = TestClock()
            engine.state.withLock {
                $0.undoSendSeconds = 0
                $0.now = clock.now.milliseconds
                $0.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("a"), Fixture.row("b")]
            }
            let app = Fixture.app(engine)
            app.clock = clock.clock
            await app.start()
            app.preferences.doneAfterAnswer = chosen
            let composer = Composer(kind: .reply, from: "i1")
            composer.answers = MailThread.ID(account: "i1", thread: "a")
            composer.to = ["ana@example.com"]
            composer.text = "Thanks!"
            app.presentedComposer = composer
            await app.send(composer)
            #expect(app.toast?.text == "Message sent.")
            #expect(engine.calls.contains("apply a done") == chosen)
            #expect(app.inboxThreads.map(\.id.thread) == (chosen ? ["b"] : ["a", "b"]))
        }
    }

    @Test func anUndoneReplyLeavesItsConversationInTheInbox() async throws {
        let (app, engine, clock) = await started()
        app.preferences.doneAfterAnswer = true
        let composer = writing(app)
        composer.answers = MailThread.ID(account: "g1", thread: "a")
        let sending = Task { await app.send(composer) }
        #expect(await eventually { app.outbox.count == 1 })
        #expect(await app.undoSend(app.outbox[0].id))
        clock.advance(by: .seconds(10))
        await sending.value
        #expect(!engine.calls.contains { $0.hasPrefix("apply") })
    }

    private func started(undo: UInt32 = 10) async -> (AppModel, FakeEngine, TestClock) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let clock = TestClock()
        engine.state.withLock {
            $0.undoSendSeconds = undo
            $0.now = clock.now.milliseconds
        }
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        return (app, engine, clock)
    }

    private func writing(_ app: AppModel) -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.to = ["ana@example.com"]
        composer.subject = "Lunch"
        composer.text = "Friday?"
        app.presentedComposer = composer
        return composer
    }

    private func message(_ subject: String) -> OutgoingMessage {
        OutgoingMessage(to: "a@b.co", cc: "", bcc: "", subject: subject, body: "", html: nil, files: [], kept: [], reply: nil)
    }
}
