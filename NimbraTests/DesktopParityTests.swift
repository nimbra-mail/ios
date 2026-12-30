import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The desktop features brought over: Find related, Search's Trash and Spam, where a search
/// result is, and Add to Calendar's reading of an invitation.
@MainActor
struct DesktopParityTests {
    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    // MARK: Find related (desktop `finder::related_query`)

    @Test func relatedMailIsFoundByTheSender() {
        let own = { (address: String) in address.lowercased() == "me@example.com" }
        let person = RelatedMail.person(sender: "ana@example.com", others: ["me@example.com"], isOwn: own)
        #expect(person == "ana@example.com")
        #expect(RelatedMail.from.query(person: person, subject: "Lunch") == "from:ana@example.com")
        #expect(RelatedMail.with.query(person: person, subject: "Lunch") == "with:ana@example.com")
    }

    @Test func aThreadTheUserWroteLastIsAboutWhomItWentTo() {
        let own = { (address: String) in address.lowercased() == "me@example.com" }
        #expect(RelatedMail.person(sender: "Me@Example.com", others: ["me@example.com", "bo@example.com"], isOwn: own) == "bo@example.com")
        let alone = RelatedMail.person(sender: "me@example.com", others: ["me@example.com"], isOwn: own)
        #expect(alone == nil)
        #expect(RelatedMail.from.query(person: alone, subject: "Note to self") == nil)
        #expect(RelatedMail.with.query(person: " ", subject: "") == nil)
    }

    @Test func aSubjectSearchLeavesOutReplyMarksAndTakesEachWord() {
        #expect(RelatedMail.subject.query(person: nil, subject: "RE: Fwd: AW: Q4 launch plan, \"final\"")
            == "subject:Q4 subject:launch subject:plan subject:final")
        #expect(RelatedMail.topic("Re[2]: Plan: Q3/Q4") == "Plan: Q3/Q4")
        #expect(RelatedMail.topic("Meeting: Tuesday") == "Meeting: Tuesday")
        #expect(RelatedMail.subject.query(person: nil, subject: "Re: ") == nil)
        // At most eight words.
        let long = (1...12).map { "w\($0)" }.joined(separator: " ")
        #expect(RelatedMail.subject.query(person: nil, subject: long)?.split(separator: " ").count == 8)
    }

    @Test func aLongAddressIsCutInItsNameAndKeepsItsDomain() {
        #expect(RelatedMail.shown("ana@example.com") == "ana@example.com")
        let shown = RelatedMail.shown("notifications+very-long-tracking-tag@github.com")
        #expect(shown == "notifications+very-l…@github.com")
        #expect(shown.count == RelatedMail.shownLength)
        let domain = "a@mail.an-extraordinarily-long-company-domain.example"
        #expect(RelatedMail.shown(domain).count == RelatedMail.shownLength)
        #expect(RelatedMail.shown(domain).hasSuffix("…"))
    }

    @Test func findRelatedOpensSearchInTheThreadsAccount() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("t1", from: "ben@example.com")] }
        let app = await app(engine)
        app.accountID = "g1"
        app.listings[ListingKey(account: "i1", mailbox: .inbox)] = Listing(threads: [
            Nimbra.MailThread(row: Fixture.row("t1", from: "ben@example.com"), account: "i1"),
        ])
        app.findRelated(.from, of: MailThread.ID(account: "i1", thread: "t1"))
        #expect(app.isSearching)
        #expect(app.searchRequest?.query == "from:ben@example.com")
        #expect(app.searchedAccount == "i1")

        await app.find("from:ben@example.com")
        #expect(engine.calls.contains("search from:ben@example.com"))
        // Closing Search goes back to the account shown.
        app.searchAccount = nil
        #expect(app.searchedAccount == "g1")
    }

    // MARK: Trash and Spam (`in:anywhere`)

    @Test func theTrashAndSpamSwitchAddsInAnywhereOnce() {
        #expect(SearchAnywhere.query("x11", anywhere: true) == "x11 in:anywhere")
        #expect(SearchAnywhere.query("x11 IN:anywhere", anywhere: true) == "x11 IN:anywhere")
        #expect(SearchAnywhere.query("x11", anywhere: false) == "x11")
        #expect(SearchAnywhere.isIn("from:ana In:Anywhere"))
        #expect(!SearchAnywhere.isIn("anywhere"))
    }

    @Test func searchAsksTheServerWithInAnywhereWhenTheSwitchIsOn() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        app.accountID = "g1"
        await app.find("launch", filters: SearchFilters(anywhere: true))
        #expect(engine.calls.contains("search launch in:anywhere"))
        await app.find("launch")
        #expect(engine.calls.contains("search launch"))
    }

    // MARK: Where a search result is (desktop `list::mailbox_of`)

    @Test func aResultSaysWhereItIs() {
        #expect(Mailbox.found(labels: []) == nil)
        #expect(Mailbox.found(labels: ["INBOX", "TRASH"]) == .trash)
        #expect(Mailbox.found(labels: ["SPAM"]) == .spam)
        #expect(Mailbox.found(labels: ["INBOX", "Label_1"]) == .inbox)
        #expect(Mailbox.found(labels: ["DRAFT"]) == .drafts)
        #expect(Mailbox.found(labels: ["SENT", "Label_1"]) == .sent)
        #expect(Mailbox.found(labels: ["Label_1"]) == .done)
        var row = Fixture.row("t")
        row.labels = ["TRASH"]
        #expect(Nimbra.MailThread(row: row, account: "g1").place == .trash)
    }

    // MARK: Add to Calendar

    @Test func anInvitationIsReadForItsEvent() throws {
        let ics = """
        BEGIN:VCALENDAR\r
        METHOD:REQUEST\r
        BEGIN:VEVENT\r
        DTSTART:20261214T200000Z\r
        DTEND:20261214T220000Z\r
        SUMMARY:Offsite dinner\\, team\r
        LOCATION:Alfama\\; Lisbon\r
        DESCRIPTION:Dinner at eight.\\nBring\r
          a jacket.\r
        URL:https://example.com/dinner\r
        BEGIN:VALARM\r
        DESCRIPTION:Reminder\r
        END:VALARM\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let invite = try #require(CalendarInvite.parse(ics))
        #expect(invite.title == "Offsite dinner, team")
        #expect(invite.location == "Alfama; Lisbon")
        #expect(invite.notes == "Dinner at eight.\nBring a jacket.")
        #expect(invite.url == URL(string: "https://example.com/dinner"))
        #expect(invite.start == Date(timeIntervalSince1970: 1_797_278_400))
        #expect(invite.end.timeIntervalSince(invite.start) == 2 * 60 * 60)
        #expect(!invite.isAllDay)
    }

    @Test func anInvitationForWholeDaysEndsOnItsLastDay() throws {
        let ics = "BEGIN:VEVENT\nDTSTART;VALUE=DATE:20261224\nDTEND;VALUE=DATE:20261226\nSUMMARY:Holidays\nEND:VEVENT"
        let invite = try #require(CalendarInvite.parse(ics))
        #expect(invite.isAllDay)
        #expect(Calendar.current.dateComponents([.day], from: invite.start, to: invite.end).day == 1)
    }

    @Test func anInvitationInAZoneOrWithADurationIsRead() throws {
        let ics = "BEGIN:VEVENT\nDTSTART;TZID=\"Europe/Lisbon\":20260701T090000\nDURATION:PT1H30M\nSUMMARY:Standup\nEND:VEVENT"
        let invite = try #require(CalendarInvite.parse(ics))
        // 9:00 in Lisbon in July is 8:00 UTC.
        #expect(invite.start == Date(timeIntervalSince1970: 1_782_892_800))
        #expect(invite.end.timeIntervalSince(invite.start) == 90 * 60)
        // A link that is not the web's is left out.
        #expect(CalendarInvite.parse("BEGIN:VEVENT\nDTSTART:20260701T090000Z\nURL:javascript:alert(1)\nEND:VEVENT")?.url == nil)
    }

    @Test func aFileWithoutAnEventIsNoInvitation() {
        #expect(CalendarInvite.parse("BEGIN:VCALENDAR\nEND:VCALENDAR") == nil)
        #expect(CalendarInvite.parse("not a calendar") == nil)
        #expect(CalendarInvite.isInvite(name: "invite.ics", mime: "application/octet-stream"))
        #expect(CalendarInvite.isInvite(name: "invite", mime: "text/calendar; method=REQUEST"))
        #expect(!CalendarInvite.isInvite(name: "plan.pdf", mime: "application/pdf"))
    }
}
