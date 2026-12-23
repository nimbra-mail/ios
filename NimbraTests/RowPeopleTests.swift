import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Who a list's row names, as the Mac's `row_people.rs` tests have it.
struct RowPeopleTests {
    private let ana = Nimbra.Person(name: "Ana Lima", email: "ana@x.test")
    private let ben = Nimbra.Person(name: "", email: "ben@x.test")
    private let dana = Nimbra.Person(name: "Dana Ruiz", email: "Dana@x.test")
    private let own = ["dana@x.test"]

    private func senders(_ people: Nimbra.Person...) -> RowPeople? {
        var thread = MailThread(row: Fixture.row("t"), account: "g1")
        thread.senders = people
        return RowPeople(thread, recipients: false, own: own)
    }

    @Test func onePersonIsNamedWholeAndTwoByFirstNamesWithTheRestCounted() {
        #expect(senders(ana)?.names(me: "Me") == "Ana Lima")
        #expect(senders(ben)?.names(me: "Me") == "ben@x.test")
        let lima = Nimbra.Person(name: "Lima, Ana", email: "ana@x.test")
        let many = senders(lima, ben, Nimbra.Person(name: "C", email: "c@x.test"), Nimbra.Person(name: "D", email: "d@x.test"))
        #expect(many?.names(me: "Me") == "Ana, ben")
        #expect(many?.more == 2)
    }

    @Test func theUserComesLastOnceAndIsMe() {
        #expect(senders(dana)?.names(me: "Me") == "Me")
        let both = senders(dana, ana, Nimbra.Person(name: "Dana", email: "dana@x.test"))
        #expect(both?.names(me: "Me") == "Ana, Me")
        #expect(both?.more == 0)
        // The user's face shows only when no one else is named.
        #expect(both?.faces.map(\.person) == [ana])
        #expect(senders(dana)?.faces.map(\.person) == [dana])
    }

    @Test func sentAndDraftsNameTheirRecipients() {
        var row = Fixture.row("t")
        row.senders = [NimbraCore.Person(name: "Dana Ruiz", address: "dana@x.test")]
        row.recipients = [NimbraCore.Person(name: "Ana Lima", address: "ana@x.test"), NimbraCore.Person(name: "", address: "ben@x.test")]
        let thread = MailThread(row: row, account: "g1")
        #expect(RowPeople(thread, recipients: true, own: own)?.names(me: "Me") == "Ana, ben")
    }

    @Test func aRowThatKnowsNoOneFallsBackToItsSender() {
        #expect(senders() == nil)
        #expect(senders(Nimbra.Person(name: " ", email: "")) == nil)
        #expect(MailThread(row: Fixture.row("t"), account: "g1").shownSender(drafts: false) == "Ben")
    }

    @Test func aDraftSaysSoOnItsRowAndItsMessage() throws {
        var row = Fixture.row("t")
        #expect(!MailThread(row: row, account: "g1").isDraft)
        row.draft = true
        #expect(MailThread(row: row, account: "g1").isDraft)
        // The sample's drafts, as the engine marks them.
        let engine = SampleEngine()
        let drafts = try engine.cachedThreads(accountId: SampleData.work.id, mailbox: .drafts)
        let first = try #require(drafts.first)
        let read = try engine.readThread(accountId: SampleData.work.id, threadId: first.id)
        #expect(read.messages.map(Message.init).last?.isDraft == true)
    }
}
