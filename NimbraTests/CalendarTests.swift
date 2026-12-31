import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The calendars in the app: read, changed with their undo time, answered from an email.
@MainActor
struct CalendarTests {
    private typealias Make = CalendarFixture

    private func signedIn(_ events: [CalendarEvent], undoSeconds: UInt32 = 5) async -> (AppModel, FakeEngine, TestClock) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.calendar.accounts = [Make.google]
            state.calendar.kept["c1"] = Make.agenda(events)
            state.undoSendSeconds = undoSeconds
        }
        let app = Fixture.app(engine)
        let clock = TestClock(now: Make.at(8))
        app.clock = clock.clock
        await app.start()
        app.calendar.day = Make.today
        await app.loadCalendar()
        return (app, engine, clock)
    }

    private func calls(_ engine: FakeEngine) -> [String] { engine.state.withLock { $0.calendar.calls } }

    private func waitFor(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() { await Task.yield(); try? await Task.sleep(for: .milliseconds(1)) }
    }

    // MARK: Changes

    @Test func anAnswerShowsAtOnceAndGoesAfterTheUndoTime() async {
        let invitation = Make.invitation("meeting", 15, 16)
        let (app, engine, clock) = await signedIn([invitation])
        #expect(app.calendarWaiting == 1)
        app.answer(invitation, .yes)
        #expect(app.calendarWaiting == 0)
        #expect(calls(engine).isEmpty)
        await waitFor { clock.sleeping > 0 }
        clock.advance(by: .seconds(5))
        await waitFor { !calls(engine).isEmpty }
        #expect(calls(engine) == ["answer meeting yes this"])
    }

    @Test func undoneTheProviderNeverHearsOfIt() async {
        let event = Make.event("lunch", 12, 13)
        let (app, engine, clock) = await signedIn([event])
        app.delete(event)
        #expect(app.calendar.book.entries(on: Make.today).isEmpty)
        if let undo = app.toast?.action { await app.run(undo) }
        #expect(app.calendar.book.entries(on: Make.today).count == 1)
        clock.advance(by: .seconds(10))
        await app.sendCalendarChanges()
        #expect(calls(engine).isEmpty)
    }

    @Test func aRefusedChangeGoesBackAndSaysWhy() async {
        let invitation = Make.invitation("meeting", 15, 16)
        let (app, engine, _) = await signedIn([invitation])
        engine.state.withLock { $0.calendar.refusal = .Offline }
        app.answer(invitation, .no)
        await app.sendCalendarChanges()
        #expect(app.calendar.book.events.first?.answer == .waiting)
        #expect(app.toast?.text == CalendarError.Offline.changeWords)
    }

    @Test func leavingTheAppSendsWhatWaits() async {
        let (app, engine, _) = await signedIn([])
        var draft = Make.event("new", 9, 10).draft
        draft.title = "Lunch"
        app.create(draft, in: Make.calendar())
        #expect(app.calendar.book.entries(on: Make.today).count == 1)
        await app.sendCalendarChanges()
        #expect(calls(engine) == ["create c1 own Lunch"])
    }

    @Test func withNoNetworkAChangeIsRefusedAtOnce() async {
        let invitation = Make.invitation("meeting", 15, 16)
        let (app, engine, _) = await signedIn([invitation])
        app.answer(invitation, .yes)
        app.hasNetwork = false
        app.answer(invitation, .no)
        #expect(app.toast?.text == CalendarError.Offline.changeWords)
        #expect(app.calendar.book.events.first?.answer == .yes)
        await app.sendCalendarChanges()
        #expect(calls(engine) == ["answer meeting yes this"])
    }

    @Test func aSecondChangeToAnEventWaitsForTheFirst() async {
        let event = Make.event("lunch", 12, 13)
        let (app, engine, _) = await signedIn([event, Make.event("call", 15, 16)])
        let first = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.calendar.held["update lunch First"] = first }
        var draft = event.draft
        draft.title = "First"
        app.change(event, to: draft)
        draft.title = "Second"
        app.change(event, to: draft)
        app.delete(Make.event("call", 15, 16))
        let sent = Task { await app.sendCalendarChanges() }
        // Another event's does not wait.
        await waitFor { calls(engine).count == 2 }
        #expect(Set(calls(engine)) == ["update lunch First this", "delete call this"])
        first.signal()
        await sent.value
        #expect(calls(engine).last == "update lunch Second this")
        #expect(app.calendar.changes.isEmpty)
        #expect(app.calendar.sending.isEmpty)
    }

    @Test func leavingTheAppReadsNothingBeforeAllWasSent() async {
        let (app, engine, _) = await signedIn([Make.event("a", 9, 10), Make.event("b", 11, 12)])
        let before = engine.state.withLock { $0.calendar.refreshed.count }
        app.delete(Make.event("a", 9, 10))
        app.delete(Make.event("b", 11, 12))
        await app.sendCalendarChanges()
        #expect(calls(engine).count == 2)
        #expect(engine.state.withLock { $0.calendar.refreshed.count } == before)
        await app.readChangedCalendars()
        #expect(engine.state.withLock { $0.calendar.refreshed.count } == before + 1)
    }

    @Test func aGuestTheProviderLeftOutIsSaid() async {
        let (app, engine, _) = await signedIn([])
        engine.state.withLock { $0.calendar.uninvited = ["leo@example.com"] }
        var draft = Make.event("new", 9, 10).draft
        draft.guests = ["ana", "leo"].map { EventGuest(email: "\($0)@example.com", name: $0, answer: .waiting, optional: false, unreached: false) }
        app.create(draft, in: Make.calendar())
        await app.sendCalendarChanges()
        #expect(app.toast?.text == "Google did not invite leo.")
    }

    // MARK: Reading

    @Test func aTimeIsFreeOnlyOnceItsMonthWasRead() async {
        let (app, engine, _) = await signedIn([Make.event("lunch", 12, 13)])
        let far = Make.day(10, month: 18)
        #expect(app.knowsCalendar(Make.at(9), Make.at(10)))
        #expect(!app.knowsCalendar(far, far))
        engine.state.withLock { $0.calendar.fresh["c1"] = Make.agenda([Make.event("trip", 9, 10, on: far)], months: far...far) }
        await app.learnCalendar(far, far)
        #expect(app.knowsCalendar(far, far))
        #expect(engine.state.withLock { $0.calendar.refreshed.last } == "c1 2027-6 2027-6")
        // What was known of the days shown is still there.
        #expect(app.knowsCalendar(Make.at(9), Make.at(10)))
        #expect(app.calendar.book.events.map(\.id).sorted() == ["lunch", "trip"])
    }

    @Test func offlineTheCalendarStaysAsItWas() async {
        let (app, engine, _) = await signedIn([Make.event("lunch", 12, 13)])
        engine.state.withLock { $0.calendar.refreshFailure = .Offline }
        await app.loadCalendar(again: true)
        #expect(app.calendar.book.entries(on: Make.today).count == 1)
        guard case .Offline = app.calendar.troubles["c1"] else {
            Issue.record("the page should say it is offline")
            return
        }
    }

    // MARK: Signing in

    @Test func googleSaysItIsNotSetUpWithoutItsOwnClient() async {
        let (app, engine, _) = await signedIn([])
        let error = await app.connectCalendar(.google, email: "me@example.com") { _, _ in
            Issue.record("the page should not open")
            return nil
        }
        guard case .NotSetUp = error else {
            Issue.record("the mail's client is not the calendar's")
            return
        }
        #expect(calls(engine).isEmpty)
    }

    @Test func aPageClosedConnectsNothingAndSaysNothing() async {
        let (app, engine, _) = await signedIn([])
        let error = await app.connectCalendar(.microsoft, email: nil) { _, _ in nil }
        #expect(error == nil)
        #expect(calls(engine).last == "cancel request")
        #expect(app.calendar.accounts.count == 1)
    }

    // MARK: Invitations in emails

    private func invite(
        _ uid: String, organizer: String = "ana@example.com", to attendees: [String] = [], recurrence: String? = nil
    ) throws -> CalendarInvite {
        let lines = [
            "BEGIN:VCALENDAR", "METHOD:REQUEST", "BEGIN:VEVENT", "UID:\(uid)", "DTSTART;VALUE=DATE:20261215", "SUMMARY:Free money",
            "ORGANIZER;CN=Ana:mailto:\(organizer)",
        ] + attendees.map { "ATTENDEE;PARTSTAT=NEEDS-ACTION:MAILTO:\($0)" } + (recurrence.map { ["RECURRENCE-ID:\($0)"] } ?? [])
            + ["END:VEVENT", "END:VCALENDAR"]
        return try #require(CalendarInvite.parse(lines.joined(separator: "\r\n")))
    }

    private func message(to addresses: [String]) -> Message {
        Message(from: Person(name: "Ana", email: "ana@example.com"), to: addresses.map { Person(name: "", email: $0) }, date: Make.at(7), body: "")
    }

    /// An app with one mail account and its calendar, at the same address, an invitation in it.
    private func invited() async throws -> (app: AppModel, mail: Nimbra.Account) {
        var invitation = Make.invitation("meeting", 15, 16)
        invitation.uid = "meeting@example.com"
        let (app, _, _) = await signedIn([invitation])
        let mail = try #require(app.accounts.first)
        app.calendar.accounts = [CalendarAccount(id: "c1", service: .google, email: mail.email, server: nil)]
        return (app, mail)
    }

    @Test func anInvitationIsAnsweredInTheCalendarOfTheAddressItCameTo() async throws {
        let (app, mail) = try await invited()
        let message = message(to: [mail.email])
        #expect(try app.event(for: invite("meeting@example.com"), in: message, of: mail.id)?.id == "meeting")
        #expect(try app.event(for: invite("another@example.com"), in: message, of: mail.id) == nil)
        app.calendar.accounts = [CalendarAccount(id: "c1", service: .google, email: "someone@else.example", server: nil)]
        #expect(try app.event(for: invite("meeting@example.com"), in: message, of: mail.id) == nil)
    }

    @Test func anInvitationToAnotherAddressIsNotAnsweredFromThisOne() async throws {
        let (app, mail) = try await invited()
        let list = message(to: ["everyone@example.com"])
        #expect(try app.event(for: invite("meeting@example.com"), in: list, of: mail.id) == nil)
        #expect(try app.event(for: invite("meeting@example.com", to: [mail.email.uppercased()]), in: list, of: mail.id)?.id == "meeting")
    }

    @Test func anInvitationFromAnotherOrganizerIsNotTheCalendars() async throws {
        let (app, mail) = try await invited()
        let forged = try invite("meeting@example.com", organizer: "eve@example.org", to: [mail.email])
        #expect(app.event(for: forged, in: message(to: [mail.email]), of: mail.id) == nil)
    }

    @Test func aTimeOfASeriesThatCannotBeReadAsksForNoAnswer() throws {
        #expect(try invite("weekly").asks)
        #expect(try invite("weekly", recurrence: "20261215T150000Z").asks)
        #expect(try !invite("weekly", recurrence: "next tuesday").asks)
    }

    @Test func theDayOpensOnItsInvitation() async {
        let invitation = Make.invitation("meeting", 15, 16, on: Make.day(17))
        let (app, _, _) = await signedIn([invitation])
        app.openCalendar(for: invitation)
        #expect(app.calendar.isOpen)
        #expect(app.calendar.day == Make.day(17))
        #expect(app.openInvitation?.id == "meeting")
        app.closeCalendar()
        #expect(app.openInvitation == nil)
    }

    @Test func anotherTimeIsAskedForInAnEmailToRead() async {
        let invitation = Make.invitation("meeting", 15, 16)
        let (app, engine, _) = await signedIn([invitation])
        let time = TimeStretch(Make.at(17), Make.at(18))
        // No mail account has the calendar's address: the user has to say which one writes.
        #expect(app.sender(for: invitation) == nil)
        await app.ask(for: time, of: invitation)
        #expect(app.composer == nil)
        await app.ask(for: time, of: invitation, from: app.accounts.first?.id)
        #expect(app.composer?.to == ["ana@example.com"])
        #expect(app.composer?.text.contains("Ana") == true)
        #expect(calls(engine).isEmpty)
    }
}
