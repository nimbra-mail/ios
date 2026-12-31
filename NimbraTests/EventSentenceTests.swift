import Foundation
import Testing
@testable import Nimbra

/// An event written as one sentence, on Tuesday 15 December 2026.
struct EventSentenceTests {
    private func read(_ text: String, _ language: String = "en_US") -> EventSentence {
        EventSentence(text, today: CalendarFixture.today, locale: Locale(identifier: language))
    }

    @Test func readsTheDayAndTheHour() {
        let lunch = read("Lunch with Ana tomorrow 1pm")
        #expect(lunch.title == "Lunch with Ana")
        #expect(lunch.day == CalendarFixture.day(16))
        #expect(lunch.start == 13 * 60)
        #expect(lunch.length == nil)
    }

    @Test func readsAnEnd() {
        let call = read("Call on Friday from 2 to 3:30pm")
        #expect(call.title == "Call")
        #expect(call.day == CalendarFixture.day(18))
        #expect(call.start == 14 * 60)
        #expect(call.length == 90)
    }

    @Test func readsTheAppsLanguage() {
        let lunch = read("Déjeuner avec Ana demain à 13h30", "fr_FR")
        #expect(lunch.title == "Déjeuner avec Ana")
        #expect(lunch.day == CalendarFixture.day(16))
        #expect(lunch.start == 13 * 60 + 30)
        let party = read("Réveillon le 24 décembre 20h", "fr_FR")
        #expect(party.title == "Réveillon")
        #expect(party.day == CalendarFixture.day(24))
    }

    @Test(arguments: ["Plan 2027", "Review of version 3", "Buy 12 chairs", "Mayor's visit"])
    func leavesWhatIsNotCertain(_ title: String) {
        let event = read(title)
        #expect(event.title == title)
        #expect(event.day == nil)
        #expect(event.start == nil)
    }
}
