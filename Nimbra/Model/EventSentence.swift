import Foundation

/// An event written in one sentence as its title: "Lunch with Ana tomorrow 1pm". Its day and
/// its hours are read here, by rules and nothing else: today, tomorrow, the weekdays and the
/// months as the app's language and English name them, and hours in numbers. What is not
/// certain stays in the title.
nonisolated struct EventSentence: Equatable, Sendable {
    var title: String
    /// The day, its first moment; nil when none is said.
    var day: Date?
    /// Minutes after midnight.
    var start: Int?
    /// In minutes, when an end is said.
    var length: Int?

    /// Longer is a text, not a sentence.
    private static let longest = 160

    init(_ text: String, today: Date, locale: Locale = .current) {
        title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.count <= Self.longest else { return }
        var rest = " \(title) "
        if let hours = Self.hours(in: rest) {
            (start, length) = (hours.start, hours.length)
            rest = Self.cut(hours.range, from: rest)
        }
        if let found = Self.day(in: rest, today: today, locale: locale) {
            day = found.day
            rest = Self.cut(found.range, from: rest)
        }
        guard start != nil || day != nil else { return }
        title = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:"))
    }

    // MARK: Hours

    private static func hours(in text: String) -> (start: Int, length: Int?, range: Range<String.Index>)? {
        // "1pm", "1:30 pm", "from 1 to 3pm"
        let twelve = /(?i)(?:^|\s)(?:from\s+)?(\d{1,2})(?::(\d{2}))?\s?(am|pm)?(?:\s?(?:-|–|to)\s?(\d{1,2})(?::(\d{2}))?)?\s?(am|pm)(?=[\s,.!?]|$)/
        if let match = text.firstMatch(of: twelve), let last = match.6.isEmpty ? nil : match.6.lowercased() {
            let hasEnd = match.4 != nil
            let first = hasEnd ? match.3?.lowercased() ?? last : last
            if let start = minutes(match.1, match.2, half: first) {
                let end = hasEnd ? minutes(match.4 ?? "", match.5, half: last) : nil
                return (start, end.flatMap { $0 > start ? $0 - start : nil }, match.range)
            }
        }
        // "13h", "13h30", "13:00", "de 13h à 14h30", "13:00-14:00"
        let whole = /(?i)(?:^|\s)(?:de\s+)?(\d{1,2})\s?[h:](?:\s?(\d{2}))?(?:\s?(?:-|–|à|to|bis)\s?(\d{1,2})\s?[h:](?:\s?(\d{2}))?)?(?=[\s,.!?]|$)/
        if let match = text.firstMatch(of: whole), let start = minutes(match.1, match.2, half: nil) {
            let end = match.3.flatMap { minutes($0, match.4, half: nil) }
            return (start, end.flatMap { $0 > start ? $0 - start : nil }, match.range)
        }
        return nil
    }

    private static func minutes(_ hour: Substring, _ minute: Substring?, half: String?) -> Int? {
        guard var hour = Int(hour), let minute = minute.map({ Int($0) }) ?? 0, minute < 60 else { return nil }
        if let half {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half == "pm" ? 12 : 0)
        }
        return hour < 24 ? hour * 60 + minute : nil
    }

    // MARK: Days

    private static func day(in text: String, today: Date, locale: Locale) -> (day: Date, range: Range<String.Index>)? {
        let calendar = Calendar.days
        let locales = [locale, Locale(identifier: "en_US")]
        // The longest first: "après-demain" is not "demain".
        var near: [(word: String, days: Int)] = []
        for locale in locales {
            let format = RelativeDateTimeFormatter()
            format.locale = locale
            format.dateTimeStyle = .named
            for days in 0...2 {
                let word = format.localizedString(from: DateComponents(day: days))
                // "in 2 days" has a number, and is no name.
                if !word.contains(where: \.isNumber) { near.append((word, days)) }
            }
        }
        for (word, days) in near.sorted(by: { $0.word.count > $1.word.count }) {
            if let range = find(word, in: text), let day = calendar.date(byAdding: .day, value: days, to: today) { return (day, range) }
        }
        for locale in locales {
            var named = calendar
            named.locale = locale
            // "24 décembre", "December 24"
            for (index, month) in named.monthSymbols.enumerated() {
                guard let range = find(month, in: text) else { continue }
                let after = text[range.upperBound...].prefixMatch(of: /\s+(\d{1,2})(?:st|nd|rd|th)?(?=[\s,.!?]|$)/)
                let before = text[..<range.lowerBound].firstMatch(of: /(\d{1,2})(?:er|\.)?\s*$/)
                guard let number = (before?.1 ?? after?.1).flatMap({ Int($0) }) else { continue }
                let whole = (before?.range.lowerBound ?? range.lowerBound)..<(before == nil ? after?.range.upperBound ?? range.upperBound : range.upperBound)
                if let day = next(DateComponents(month: index + 1, day: number), from: today) { return (day, whole) }
            }
            for (index, weekday) in named.weekdaySymbols.enumerated() {
                guard let range = find(weekday, in: text) else { continue }
                // Today's name is the next one: today is said "today".
                let from = calendar.date(byAdding: .day, value: 1, to: today) ?? today
                if let day = next(DateComponents(weekday: index + 1), from: from) { return (day, range) }
            }
        }
        return nil
    }

    /// The first such day from `date` on.
    private static func next(_ parts: DateComponents, from date: Date) -> Date? {
        let calendar = Calendar.days
        let before = date.addingTimeInterval(-1)
        guard let found = calendar.nextDate(after: before, matching: parts, matchingPolicy: .strict) else { return nil }
        return calendar.startOfDay(for: found)
    }

    /// A whole word, in capitals or not; within the others in a language without spaces.
    private static func find(_ word: String, in text: String) -> Range<String.Index>? {
        guard !word.isEmpty, let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        if word.unicodeScalars.contains(where: { $0.properties.isIdeographic || (0xAC00...0xD7A3).contains($0.value) }) { return range }
        let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
        let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
        return before.isLetter || before == "-" || after.isLetter ? nil : range
    }

    /// The small words that go before a day or an hour, in the languages that have them.
    private static let leads: Set<String> = [
        "at", "on", "à", "le", "am", "um", "el", "a", "las", "alle", "op", "om", "på", "kl", "kl.", "klo", "o", "ve", "la", "saat",
    ]

    /// `text` without `range`, nor the small words right before it.
    private static func cut(_ range: Range<String.Index>, from text: String) -> String {
        var before = text[..<range.lowerBound].split(separator: " ", omittingEmptySubsequences: true)
        while before.count > 1, let last = before.last, leads.contains(last.lowercased()) { before.removeLast() }
        return " " + before.joined(separator: " ") + " " + text[range.upperBound...] + " "
    }
}
