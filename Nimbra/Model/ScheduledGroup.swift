import Foundation

/// The messages of the Scheduled list that go on one day, under its overline: TODAY,
/// TOMORROW, else the date.
nonisolated struct ScheduledGroup: Identifiable, Equatable, Sendable {
    /// The day's start.
    let id: Date
    var items: [ScheduledItem]

    /// `items`, soonest first, by day.
    static func group(_ items: [ScheduledItem], calendar: Calendar = .current) -> [ScheduledGroup] {
        var groups: [ScheduledGroup] = []
        for item in items {
            let day = calendar.startOfDay(for: item.date)
            if groups.last?.id == day {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(ScheduledGroup(id: day, items: [item]))
            }
        }
        return groups
    }

    func title(now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(id, inSameDayAs: now) { return String(localized: "TODAY") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(id, inSameDayAs: tomorrow) {
            return String(localized: "TOMORROW")
        }
        let day = Date.FormatStyle.dateTime.weekday(.wide).month(.abbreviated).day()
        let isThisYear = calendar.isDate(id, equalTo: now, toGranularity: .year)
        return id.formatted(isThisYear ? day : day.year()).uppercased()
    }
}
