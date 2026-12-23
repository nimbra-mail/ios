import Foundation
import NimbraCore

/// A time typed in words ("7d", "fri 4pm", "3/4 9am"), read by the engine as the Mac reads
/// it: which way its dates go in the app's language, the forms to offer, and what was
/// understood in words.
nonisolated struct SnoozeText: Sendable {
    /// The language the app is shown in ("en", "pt-BR").
    let language: String

    init(language: String = Bundle.main.preferredLocalizations.first ?? "en") {
        self.language = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? "en"
    }

    /// What `text` means from `now`; nil when it is no time, or one gone by. Memory only.
    func read(_ text: String, now: Date = .now) -> SnoozeGuess? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return parseSnoozeText(text: text, nowMs: now.milliseconds, monthFirst: monthFirst)
    }

    /// Forms that can be typed: `brief` for the field's placeholder, more for the hint under it.
    func examples(brief: Bool) -> String {
        snoozeTextExamples(english: isEnglish, brief: brief)
    }

    /// Whether "3/4" is the 4th of March, as the Mac's `when::month_first`; a language the
    /// app does not have shows English.
    var monthFirst: Bool { !Self.dayFirst.contains(language) }

    /// Whether the app is in English, whose words the engine reads.
    var isEnglish: Bool { monthFirst && !Self.yearFirst.contains(language) }

    /// The app's languages that write a date's day before its month.
    private static let dayFirst: Set<String> = [
        "cs", "da", "de", "el", "es", "fi", "fr", "it", "nb", "nl", "pl", "pt", "ro", "ru", "sq", "sv", "tr", "uk",
    ]
    private static let yearFirst: Set<String> = ["ja", "ko", "zh", "hu"]

    // MARK: Showing

    /// The exact day and time of a guess: "Tue, Dec 22, 4:00 PM", with the year when it is
    /// another one.
    static func exact(_ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        style = style.weekday(.abbreviated).month(.abbreviated).day()
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style) + ", " + date.formatted(time)
    }

    /// "4:00 PM", as the locale writes it.
    static func time(_ time: TimeOfDay, locale: Locale = .current) -> String {
        shown(CalendarDay(year: 2001, month: 1, day: 1), at: time) { style(.shortened, locale) }
    }

    /// "Friday".
    static func weekday(_ day: CalendarDay, locale: Locale = .current) -> String {
        shown(day) { style(.omitted, locale).weekday(.wide) }
    }

    /// "Friday, January 15", or "Jan 15, 2027" `withYear`.
    static func date(_ day: CalendarDay, withYear: Bool, locale: Locale = .current) -> String {
        shown(day) {
            withYear
                ? style(.omitted, locale).month(.abbreviated).day().year()
                : style(.omitted, locale).weekday(.wide).month(.wide).day()
        }
    }

    /// The engine's days are Gregorian and have no time zone: written in one of their own.
    private static let days: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func style(_ time: Date.FormatStyle.TimeStyle, _ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: time, locale: locale, calendar: days, timeZone: .gmt)
    }

    private static func shown(_ day: CalendarDay, at time: TimeOfDay = TimeOfDay(hour: 12, minute: 0), as style: () -> Date.FormatStyle) -> String {
        var parts = DateComponents()
        parts.year = Int(day.year)
        parts.month = Int(day.month)
        parts.day = Int(day.day)
        parts.hour = Int(time.hour)
        parts.minute = Int(time.minute)
        return days.date(from: parts).map { $0.formatted(style()) } ?? ""
    }
}

nonisolated extension SnoozeLabel {
    /// What a typed time was understood as, in the Mac's words.
    var text: String {
        switch self {
        case .inMinutes(let minutes): return String(localized: "In \(Int(minutes)) minutes")
        case .inHours(let hours): return String(localized: "In \(Int(hours)) hours")
        case .inHoursMinutes(let hours, let minutes): return String(localized: "In \(Int(hours))h \(Int(minutes))min")
        case .inDays(let days): return String(localized: "In \(Int(days)) days")
        case .inWeeks(let weeks): return String(localized: "In \(Int(weeks)) weeks")
        case .inMonths(let months): return String(localized: "In \(Int(months)) months")
        case .inYears(let years): return String(localized: "In \(Int(years)) years")
        case .todayAt(let time): return String(localized: "Today, \(SnoozeText.time(time))")
        case .tomorrowAt(let time): return String(localized: "Tomorrow, \(SnoozeText.time(time))")
        case .nextWeekday(let day): return String(localized: "\(SnoozeText.weekday(day)) next week")
        case .weekday(let day): return SnoozeText.weekday(day)
        case .date(let day, let withYear): return SnoozeText.date(day, withYear: withYear)
        default: return namedTime
        }
    }

    /// The times with a name of their own.
    private var namedTime: String {
        switch self {
        case .laterToday: String(localized: "Later today")
        case .inThreeHours: String(localized: "In three hours")
        case .tomorrow: String(localized: "Tomorrow")
        case .tomorrowEvening: String(localized: "Tomorrow evening")
        case .thisAfternoon: String(localized: "This afternoon")
        case .thisEvening: String(localized: "This evening")
        case .tonight: String(localized: "Tonight")
        case .endOfDay: String(localized: "End of day")
        case .endOfWeek: String(localized: "End of week")
        case .endOfMonth: String(localized: "End of month")
        case .thisWeekend: String(localized: "This weekend")
        case .nextWeekend: String(localized: "Next weekend")
        case .nextWeek: String(localized: "Next week")
        case .nextMonth: String(localized: "Next month")
        case .nextYear: String(localized: "Next year")
        default: ""
        }
    }
}
