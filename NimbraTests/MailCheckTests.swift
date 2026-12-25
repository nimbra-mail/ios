import Foundation
import NimbraCore
import Testing
@testable import Nimbra

@MainActor
struct MailCheckTests {
    @Test func aBackgroundCheckDuringAnExistingCheckFindsTheNewArrival() async {
        let engine = FakeEngine(accounts: [Fixture.imap, Fixture.gmail])
        let app = Fixture.app(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.checkForNewMail(canAsk: false)
        engine.state.withLock { $0.checkDelayByAccount["g1"] = 1.0 }
        let before = engine.calls.count
        let ongoing = Task { await app.checkForNewMail(canAsk: true) }
        // The IMAP account has already been checked. Another arrival is found on the next check.
        #expect(await eventually {
            let calls = engine.calls.dropFirst(before)
            return calls.contains { $0.hasPrefix("check g1") } && calls.contains { $0.hasPrefix("check i1") } && app.mailCheckGates["i1"] == nil
        })
        let row = Fixture.row("arrival", unread: true)
        engine.state.withLock { state in
            state.changes["i1"] = SyncResult(cursor: "later", changedThreads: [row.id], newUnreadInbox: [row.id], named: [row], moreNew: 0, notify: true, expired: false)
        }
        #expect(await app.runBackgroundRefresh(budget: .seconds(5)))
        await ongoing.value
        #expect(engine.calls.dropFirst(before).filter { $0.hasPrefix("check i1") } == ["check i1 c-i1", "check i1 c-i1"])
        #expect(app.notificationStore.cursor("i1") == "later")
        #expect(notifier.shown.map(\.id).filter { $0 == "acct:i1:arrival" }.count == 1)
    }

    @Test func aCheckDuringOneOfTheSameAccountStartsFromTheCursorItLeft() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.checkForNewMail(canAsk: false)
        let row = Fixture.row("arrival", unread: true)
        engine.state.withLock { state in
            state.checkDelay = 0.3
            state.changes["i1"] = SyncResult(cursor: "later", changedThreads: [row.id], newUnreadInbox: [row.id], named: [row], moreNew: 0, notify: true, expired: false)
        }
        let before = engine.calls.count
        let ongoing = Task { await app.checkForNewMail(canAsk: false) }
        #expect(await eventually { engine.calls.dropFirst(before).contains("check i1 c-i1") })
        #expect(await app.checkForNewMail(canAsk: false))
        #expect(await ongoing.value)
        #expect(engine.calls.dropFirst(before).filter { $0.hasPrefix("check i1") } == ["check i1 c-i1", "check i1 later"])
        #expect(notifier.shown.map(\.id) == ["acct:i1:arrival"])
        #expect(app.mailCheckGates.isEmpty)
    }

    @Test func aCancelledWaitingCheckLetsTheNextRequestRun() async {
        let gate = MailCheckGate()
        #expect(await gate.acquire())
        let waiting = Task { await gate.acquire() }
        await Task.yield()
        waiting.cancel()
        #expect(await waiting.value == false)
        #expect(gate.isHeld)
        gate.release()
        #expect(!gate.isHeld)
        #expect(await gate.acquire())
        gate.release()
    }
    @Test func aWaitingRequestCanExpireWithoutBlockingTheNextCheck() async {
        let gate = MailCheckGate()
        #expect(await gate.acquire())
        #expect(await gate.acquire(within: .milliseconds(20)) == false)
        #expect(gate.isHeld)
        gate.release()
        #expect(await gate.acquire())
        gate.release()
    }
    @Test func accountChecksDoNotBlockATargetedCheckOfAnotherAccount() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        let initial = engine.calls.count
        engine.state.withLock { $0.checkDelay = 0.5 }
        let ongoing = Task { await app.checkForNewMail(canAsk: false, only: ["g1"]) }
        #expect(await eventually { engine.calls.dropFirst(initial).contains("check g1 -") })
        engine.state.withLock { $0.checkDelay = 0 }
        #expect(await app.checkForNewMail(canAsk: false, only: ["i1"], waitForGate: .milliseconds(20)))
        #expect(engine.calls.contains("check i1 -"))
        #expect(await ongoing.value)
    }
    @Test func waitingForACheckDoesNotStarveBackgroundOutboxWork() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        engine.state.withLock { state in
            state.checkDelay = 0.5
            state.waiting["i1"] = 1
            state.catchUp = CatchUpResult(changes: 0, sent: 1, movedToDrafts: [], done: true)
        }
        let ongoing = Task { await app.checkForNewMail(canAsk: false) }
        #expect(await eventually { engine.calls.contains("check i1 -") })
        #expect(await app.runBackgroundRefresh(budget: .milliseconds(150)) == false)
        #expect(engine.calls.contains("catchUp i1"))
        _ = await ongoing.value
    }
}
