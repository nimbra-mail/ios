import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Gatekeeper: who waits, answering them, and the switch of each account.
@MainActor
struct GatekeeperTests {
    private let gmailInbox = ListingKey(account: "g1", mailbox: .inbox)
    private let imapInbox = ListingKey(account: "i1", mailbox: .inbox)

    // MARK: Who waits

    @Test func theLineCountsPeopleOnceForEachAccount() async {
        let (app, _) = await started()
        // Nora wrote twice, once with capitals; she writes to both accounts.
        #expect(app.waitingMail(in: gmailInbox).map(\.id.thread) == ["nora2", "hotel", "nora1"])
        #expect(app.waitingSenders(in: gmailInbox).map(\.id.thread) == ["nora2", "hotel"])
        #expect(app.waitingSenders(in: imapInbox).map(\.id.thread) == ["other"])
        #expect(app.waitingSenders(in: .allInboxes).count == 3)
    }

    @Test func onlyAnInboxHasTheLine() async {
        let (app, _) = await started()
        #expect(app.waitingMail(in: ListingKey(account: "g1", mailbox: .sent)).isEmpty)
        #expect(app.waitingMail(in: .every(.starred)).isEmpty)
        #expect(app.waitingMail(in: nil).isEmpty)
    }

    @Test func openingTheListLooksThroughTheInboxesAgain() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.heldFresh = ["g1": [Fixture.row("late", from: "late@example.com")]] }
        await app.checkWaitingMail()
        #expect(engine.calls.contains("checkScreener"))
        #expect(app.waitingMail.map(\.id.thread) == ["late"])
    }

    @Test func someoneFoundToBeKnownIsInTheInboxAtOnce() async {
        let (app, engine) = await started()
        engine.state.withLock { state in
            let known = state.held["g1"]?.filter { $0.id == "hotel" } ?? []
            state.cached[ListingKey(account: "g1", mailbox: .inbox), default: []] += known
            var held = state.held
            held["g1"]?.removeAll { $0.id == "hotel" }
            state.heldFresh = held
        }
        await app.checkWaitingMail()
        #expect(!app.isWaiting(id("g1", "hotel")))
        #expect(lists("hotel", in: app))
    }

    @Test func offlineTheListKeepsWhoTheDeviceKnows() async {
        let (app, engine) = await started()
        engine.fail("checkScreener", with: .Offline)
        await app.checkWaitingMail()
        #expect(app.waitingMail.count == 4)
    }

    @Test func aReadOvertakenByAnotherSpaceIsDropped() async throws {
        let (app, engine) = await started()
        await app.addSpace(name: "Work", icon: nil, color: nil, moving: ["i1"], shows: false)
        let spaces = app.spaces
        let personal = try #require(spaces.first { $0.name != "Work" }?.id)
        let work = try #require(spaces.first { $0.name == "Work" }?.id)
        await app.switchSpace(personal)
        await app.loadWaitingMail()
        #expect(Set(app.waitingMail.map(\.id.account)) == ["g1"])

        let gate = DispatchSemaphore(value: 0)
        let (reads, reading) = AsyncStream.makeStream(of: Void.self)
        engine.state.withLock { state in
            state.heldGate = gate
            state.heldStarted = reading
        }
        let slow = Task { await app.loadWaitingMail() }
        for await _ in reads { break }
        engine.state.withLock { state in
            state.heldGate = nil
            state.heldStarted = nil
        }
        // The engine is busy with the slow read: the switch goes through once it is let go.
        let switching = Task { await app.switchSpace(work) }
        gate.signal()
        await slow.value
        await switching.value
        #expect(Set(app.waitingMail.map(\.id.account)) == ["i1"])
    }

    @Test func aReadOvertakenByAnAnswerDoesNotBringTheSenderBack() async {
        let (app, engine) = await started()
        let gate = DispatchSemaphore(value: 0)
        let (reads, reading) = AsyncStream.makeStream(of: Void.self)
        engine.state.withLock { state in
            state.heldGate = gate
            state.heldStarted = reading
        }
        let slow = Task { await app.loadWaitingMail() }
        for await _ in reads { break }
        engine.state.withLock { state in
            state.heldGate = nil
            state.heldStarted = nil
        }
        let answering = Task { await app.answerSender(of: id("g1", "hotel"), accept: true) }
        while app.isWaiting(id("g1", "hotel")) { await Task.yield() }
        gate.signal()
        await slow.value
        #expect(!app.isWaiting(id("g1", "hotel")))
        await answering.value
        #expect(!app.isWaiting(id("g1", "hotel")))
    }

    // MARK: Answering

    @Test func acceptLetsAllTheirMailInThatAccountIn() async {
        let (app, engine) = await started()
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        #expect(engine.calls.contains("letSenderIn g1 nora@example.com"))
        // The same address still waits in the other account.
        #expect(app.waitingMail.map(\.id.thread) == ["other", "hotel"])
        #expect(app.listings[gmailInbox]?.threads.map(\.id.thread).contains("nora1") == true)
        #expect(app.listings[gmailInbox]?.threads.map(\.id.thread).contains("nora2") == true)
        #expect(app.toast?.text == "Ben can reach your inbox")
        #expect(app.toast?.action != nil)
    }

    @Test func mailLetInIsFiltered() async {
        let (app, engine) = await started()
        await app.filterSweep?.value
        let sweeps = { engine.calls.count { $0 == "sweep g1" } }
        let before = sweeps()
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(sweeps() == before)
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        for _ in 0..<1000 where sweeps() == before { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(sweeps() == before + 1)
    }

    @Test func blockSendsThemToBlockedAndNotTheInbox() async {
        let (app, engine) = await started()
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(engine.calls.contains("blockWaitingSender g1 hotel@example.com"))
        #expect(!app.isWaiting(id("g1", "hotel")))
        #expect(app.listings[gmailInbox]?.threads.contains { $0.id.thread == "hotel" } == false)
        #expect(app.toast?.text == "Blocked Ben")
    }

    @Test func aRefusedBlockPutsThemBackAndSaysWhy() async {
        let (app, engine) = await started()
        let before = app.waitingMail
        engine.fail("blockWaitingSender", with: .Failed(message: "The server said no."), times: 5)
        await app.answerSender(of: id("g1", "nora1"), accept: false)
        #expect(app.waitingMail.map(\.id) == before.map(\.id))
        #expect(app.toast?.text.contains("The server said no.") == true)
        #expect(app.toast?.action == nil)
    }

    @Test func offlineBlockWaitsButAcceptWorks() async {
        let (app, engine) = await started()
        engine.fail("blockWaitingSender", with: .Offline, times: 5)
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(app.isWaiting(id("g1", "hotel")))
        #expect(app.toast?.text == "You’re offline. Blocking a sender needs a connection.")
        // The inbox cannot be refreshed: what the device keeps shows them.
        engine.fail("refreshMailbox", with: .Offline, times: 50)
        await app.answerSender(of: id("g1", "hotel"), accept: true)
        #expect(!app.isWaiting(id("g1", "hotel")))
        #expect(app.listings[gmailInbox]?.threads.contains { $0.id.thread == "hotel" } == true)
    }

    @Test func undoTakesBackThatAnswerOnly() async throws {
        let (app, engine) = await started()
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        let undoNora = try #require(app.toastUndos.values.first)
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        await undoNora()
        #expect(engine.calls.filter { $0.hasPrefix("undoSenderAnswer") } == ["undoSenderAnswer g1 nora@example.com"])
        #expect(Set(app.waitingMail.map(\.id.thread)) == ["other", "nora1", "nora2"])
        #expect(app.listings[gmailInbox]?.threads.contains { $0.id.thread.hasPrefix("nora") } == false)
    }

    @Test func theLastAnswerLeavesTheListEmpty() async {
        let (app, _) = await started()
        #expect(!app.waitingMail(in: gmailInbox).isEmpty)
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(app.waitingMail(in: gmailInbox).isEmpty)
        #expect(app.waitingMail(in: .allInboxes).count == 1)
    }

    @Test(arguments: [true, false]) func theOpenMailGoesBackToTheListThenToTheInbox(last: Bool) async {
        let (app, engine) = await started()
        if last {
            await app.answerSender(of: id("g1", "hotel"), accept: true)
        }
        var left: [String] = []
        let place = GatekeeperPlace(key: gmailInbox, open: {}, leaveThread: { left.append("thread") }, close: { left.append("list") })
        place.answer(id("g1", "nora1"), true, app)
        // At once, without waiting for the engine.
        #expect(left == (last ? ["thread", "list"] : ["thread"]))
        while !engine.calls.contains("letSenderIn g1 nora@example.com") { await Task.yield() }
    }

    @Test func undoOfABlockOfflineSaysSoAndIsOfferedAgain() async throws {
        let (app, engine) = await started()
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        let undo = try #require(app.toastUndos.values.first)
        engine.fail("undoSenderAnswer", with: .Offline)
        await undo()
        #expect(app.toast?.text == "You’re offline. Undoing a block needs a connection.")
        #expect(app.toast?.action != nil)
        #expect(!app.isWaiting(id("g1", "hotel")))
        let again = try #require(app.toastUndos.values.first)
        await again()
        #expect(app.isWaiting(id("g1", "hotel")))
    }

    @Test func aSecondTapDoesNotAnswerForTheNextPerson() async {
        let (app, engine) = await started()
        let clock = TestClock()
        app.clock = clock.clock
        let place = GatekeeperPlace(key: .allInboxes, open: {}, leaveThread: {}, close: {})
        place.answer(id("g1", "nora1"), true, app)
        #expect(await eventually { !app.isWaiting(id("g1", "nora1")) })
        clock.advance(by: .milliseconds(300))
        place.answer(id("g1", "hotel"), true, app)
        // Ignored, it does not hold the buttons longer.
        clock.advance(by: .milliseconds(150))
        place.answer(id("i1", "other"), false, app)
        #expect(await eventually { engine.calls.contains("blockWaitingSender i1 nora@example.com") })
        #expect(!engine.calls.contains("letSenderIn g1 hotel@example.com"))
        #expect(app.isWaiting(id("g1", "hotel")))
    }

    @Test func answersInARowShareANoticeWhoseUndoTakesAllBack() async throws {
        let (app, _) = await started()
        let before = Set(app.waitingMail.map(\.id))
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(app.toast?.text == "2 senders answered")
        await app.run(try #require(app.toast?.action))
        #expect(Set(app.waitingMail.map(\.id)) == before)
        #expect(!lists("nora1", in: app))
        #expect(app.toast == nil)
        // Taken back, they are not counted with the next.
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(app.toast?.text == "Blocked Ben")
    }

    @Test func anAnswerAfterTheNoticeIsGoneHasItsOwn() async {
        let (app, _) = await started()
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        app.dismissToast()
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        #expect(app.toast?.text == "Blocked Ben")
    }

    @Test func undoOfSeveralOfflineTakesBackWhatItCanAndOffersTheRestAgain() async throws {
        let (app, engine) = await started()
        await app.answerSender(of: id("g1", "hotel"), accept: false)
        await app.answerSender(of: id("g1", "nora1"), accept: true)
        // The block's Undo fails; the other goes through.
        engine.fail("undoSenderAnswer", with: .Offline)
        await app.run(try #require(app.toast?.action))
        #expect(app.isWaiting(id("g1", "nora1")))
        #expect(!app.isWaiting(id("g1", "hotel")))
        #expect(app.toast?.text == "You’re offline. Undoing a block needs a connection.")
        await app.run(try #require(app.toast?.action))
        #expect(app.isWaiting(id("g1", "hotel")))
    }

    // MARK: A refresh under way

    @Test func aRefreshUnderWayKeepsTheAnswerAndItsUndo() async throws {
        let (app, engine) = await started()
        // Its rows are read before the answer, and listed after it.
        try await refreshing(app, engine) { await app.answerSender(of: id("g1", "nora1"), accept: true) }
        #expect(lists("nora1", in: app))
        #expect(lists("nora2", in: app))
        #expect(!app.isWaiting(id("g1", "nora1")))

        let undo = try #require(app.toastUndos.values.first)
        try await refreshing(app, engine) { await undo() }
        #expect(!lists("nora1", in: app))
        #expect(lists("known", in: app))
        #expect(app.isWaiting(id("g1", "nora1")))
    }

    @Test func aRefreshOfAllInboxesUnderWayKeepsTheAnswer() async {
        let (app, engine) = await started()
        var known = Fixture.row("known")
        known.accountId = "g1"
        let rows = [known]
        engine.state.withLock { state in
            state.allInboxes = rows
            state.allInboxesPageRows = rows
        }
        await app.showAllInboxes()
        let gate = DispatchSemaphore(value: 0)
        let (asks, asking) = AsyncStream.makeStream(of: Mailbox.self)
        engine.state.withLock { state in
            state.everyGate = gate
            state.everyStarted = asking
        }
        let merging = Task { await app.refreshAllInboxes() }
        for await _ in asks { break }
        // The account's own refresh does not get through.
        engine.fail("refreshMailbox", with: .Offline, times: 50)
        await app.answerSender(of: id("g1", "hotel"), accept: true)
        engine.state.withLock { state in
            state.everyGate = nil
            state.everyStarted = nil
        }
        gate.signal()
        await merging.value
        #expect(Set(app.allInboxesListing?.threads.map(\.id.thread) ?? []) == ["hotel", "known"])
    }

    // MARK: Moved and snoozed

    @Test func moveToTakesAWaitingMailOutOfTheInbox() async throws {
        let (app, engine) = await started()
        await app.loadMailboxes("g1")
        let label = try #require(app.labels("g1").first)
        #expect(app.source(of: id("g1", "hotel")) == .inbox)
        await app.move(id("g1", "hotel"), to: label)
        #expect(engine.calls.contains("moveToLabel hotel \(label.id) inbox"))
        #expect(app.waitingMail(in: gmailInbox).map(\.id.thread) == ["nora2", "nora1"])
    }

    @Test func aRefusedMoveLeavesItWaiting() async throws {
        let (app, engine) = await started()
        await app.loadMailboxes("g1")
        let label = try #require(app.labels("g1").first)
        engine.fail("moveToLabel", with: .Failed(message: "The server said no."), times: 5)
        await app.move(id("g1", "hotel"), to: label)
        #expect(app.waitingMail(in: gmailInbox).map(\.id.thread) == ["nora2", "hotel", "nora1"])
        #expect(app.thread(id("g1", "hotel"))?.labels.contains(label.name) == false)
    }

    @Test func aRefusedSnoozeLeavesItWaiting() async {
        let (app, engine) = await started()
        engine.fail("snooze", with: .Failed(message: "The server said no."), times: 5)
        let undo = await app.snooze(id("g1", "hotel"), until: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(undo == nil)
        #expect(app.waitingMail(in: gmailInbox).map(\.id.thread) == ["nora2", "hotel", "nora1"])
    }

    // MARK: Settings

    @Test func theSwitchTurnsItOnAndOff() async {
        let (app, engine) = await started()
        await app.loadGatekeeper()
        #expect(app.gatekeeperOn == ["g1", "i1"])
        await app.setGatekeeper(false, for: "g1")
        #expect(engine.calls.contains("setScreener g1 false"))
        #expect(app.gatekeeperOn == ["i1"])
        #expect(app.waitingMail(in: gmailInbox).isEmpty)
        await app.setGatekeeper(true, for: "o1")
        #expect(app.gatekeeperOn == ["i1", "o1"])
    }

    @Test func aRefusedSwitchGoesBackAndSaysSo() async {
        let (app, engine) = await started()
        await app.loadGatekeeper()
        app.alert = nil
        engine.fail("setScreener", with: .Failed(message: "disk"), times: 5)
        await app.setGatekeeper(false, for: "g1")
        #expect(app.gatekeeperOn.contains("g1"))
        #expect(app.changingGatekeeper.isEmpty)
        #expect(app.alert?.message == "This setting could not be changed.")
    }

    // MARK: Push

    @Test func aMicrosoftAccountHoldingMailBackIsNotPushed() async {
        // Its push is filled in by the extension, which cannot tell who waits.
        let (app, _) = await started()
        #expect(!app.pushTellsTooMuch("o1"))
        await app.setGatekeeper(true, for: "o1")
        #expect(app.pushTellsTooMuch("o1"))
        await app.loadGatekeeper()
        #expect(!app.pushTellsTooMuch("g1"))
    }

    @Test func aGatekeeperThatCannotBeReadStaysAsItWasAndIsNotPushed() async {
        let (app, engine) = await started()
        await app.loadGatekeeper()
        #expect(!app.pushTellsTooMuch("o1"))
        engine.fail("screenerOn", with: .Failed(message: "disk"), times: 100)
        await app.loadGatekeeper()
        #expect(app.gatekeeperOn == ["g1", "i1"])
        #expect(app.pushTellsTooMuch("o1"))
        engine.state.withLock { $0.failures["screenerOn"] = nil }
        await app.loadGatekeeper()
        #expect(app.gatekeeperOn == ["g1", "i1"])
        #expect(!app.pushTellsTooMuch("o1"))
    }

    // MARK: Fixtures

    private func lists(_ thread: String, in app: AppModel) -> Bool {
        app.listings[gmailInbox]?.threads.contains { $0.id.thread == thread } == true
    }

    /// Runs `change` while a refresh of the Gmail inbox has read its rows and not listed them yet.
    private func refreshing(_ app: AppModel, _ engine: FakeEngine, _ change: () async -> Void) async throws {
        let gate = DispatchSemaphore(value: 0)
        func asked() -> Int { engine.calls.count { $0 == "counts g1" } }
        let before = asked()
        engine.state.withLock { $0.countsGate = gate }
        let refresh = Task { await app.refresh(gmailInbox) }
        let started = await eventually { asked() > before }
        await change()
        engine.state.withLock { $0.countsGate = nil }
        gate.signal()
        await refresh.value
        try #require(started)
    }

    private func id(_ account: String, _ thread: String) -> Nimbra.MailThread.ID {
        Nimbra.MailThread.ID(account: account, thread: thread)
    }

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            let inbox = [Fixture.row("known", at: 1_800_000_000)]
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = inbox
            state.fresh[ListingKey(account: "g1", mailbox: .inbox)] = ThreadPage(threads: inbox, nextPage: nil)
            state.screening = ["g1", "i1"]
            state.held = [
                "g1": [
                    Fixture.row("nora2", at: 1_800_000_300, from: "Nora@example.com"),
                    Fixture.row("hotel", at: 1_800_000_200, from: "hotel@example.com"),
                    Fixture.row("nora1", at: 1_800_000_100, from: "nora@example.com"),
                ],
                "i1": [Fixture.row("other", at: 1_800_000_250, from: "nora@example.com")],
            ]
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadWaitingMail()
        return (app, engine)
    }
}
