import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A time typed in words: which way its dates read, and the exact time shown for it.
struct SnoozeTextTests {
    private let english = Locale(identifier: "en_US")

    @Test func slashDatesPutTheMonthFirstWhereTheLanguageDoes() {
        for language in ["en", "ja", "ko", "zh-Hans", "hu"] { #expect(SnoozeText(language: language).monthFirst, "\(language)") }
        for language in ["de", "fr", "pt-BR", "nb", "ru", "sq", "cs"] { #expect(!SnoozeText(language: language).monthFirst, "\(language)") }
        // A language the app does not have is shown in English.
        #expect(SnoozeText(language: "ar").monthFirst)
        #expect(SnoozeText(language: "ar").isEnglish)
        #expect(!SnoozeText(language: "ja").isEnglish)
        #expect(!SnoozeText(language: "de").isEnglish)
    }

    @Test func theEngineReadsWhatIsTypedInTheAppsLanguage() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SnoozeText(language: "en").read("  ", now: now) == nil)
        #expect(SnoozeText(language: "en").read("qwerty", now: now) == nil)
        let week = try #require(SnoozeText(language: "de").read("7d", now: now))
        #expect(week.atMs > now.milliseconds)
        let march = try #require(SnoozeText(language: "en").read("3/4", now: now))
        let april = try #require(SnoozeText(language: "de").read("3/4", now: now))
        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.component(.month, from: Date(milliseconds: march.atMs)) == 3)
        #expect(calendar.component(.month, from: Date(milliseconds: april.atMs)) == 4)
        #expect(!SnoozeText(language: "ja").examples(brief: true).isEmpty)
    }

    @Test func aDayReadsWithItsYearOnlyWhenItIsAnother() {
        let day = CalendarDay(year: 2027, month: 1, day: 15)
        #expect(SnoozeText.weekday(day, locale: english) == "Friday")
        #expect(SnoozeText.date(day, withYear: false, locale: english) == "Friday, January 15")
        #expect(SnoozeText.date(day, withYear: true, locale: english) == "Jan 15, 2027")
    }

    @Test func theExactTimeHasItsYearOnlyWhenItIsAnother() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)))
        let soon = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 16)))
        let later = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 16)))
        #expect(SnoozeText.exact(soon, now: now, calendar: calendar, locale: english).hasPrefix("Tue, Dec 22, 4:00"))
        #expect(SnoozeText.exact(later, now: now, calendar: calendar, locale: english).hasPrefix("Tue, Jan 5, 2027, 4:00"))
    }
}
