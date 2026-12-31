import Foundation

/// Where a day's events are on its hours: beside each other when they take the same time.
nonisolated struct DayLayout: Equatable, Sendable {
    struct Block: Identifiable, Equatable, Sendable {
        let entry: CalendarBook.Entry
        /// In hours from midnight.
        let start: Double
        let end: Double
        var column = 0
        /// How many share the width.
        var columns = 1

        var id: EventKey { entry.id }
    }

    /// The hours shown: 7 to 21, and further for an event that is.
    let hours: Range<Int>
    let blocks: [Block]
    /// The events of whole days, over the hours.
    let allDay: [CalendarBook.Entry]

    /// The shortest an event is drawn, in hours.
    static let shortest = 0.4

    init(_ entries: [CalendarBook.Entry], on day: Date) {
        allDay = entries.filter { $0.event.isAllDay || $0.end.timeIntervalSince($0.start) >= 24 * 60 * 60 }
        let whole = Set(allDay.map(\.id))
        var placed: [Block] = []
        var open: [Block] = []
        var ends: [Double] = []
        func close() {
            placed += open.map { block in
                var block = block
                block.columns = ends.count
                return block
            }
            open = []
            ends = []
        }
        for entry in entries where !whole.contains(entry.id) {
            let start = Self.hour(entry.start, on: day)
            var block = Block(entry: entry, start: start, end: max(Self.hour(entry.end, on: day), min(start + Self.shortest, 24)))
            // Nothing before it goes on: it has the width again.
            if ends.allSatisfy({ $0 <= start }) { close() }
            if let free = ends.firstIndex(where: { $0 <= start }) {
                block.column = free
                ends[free] = block.end
            } else {
                block.column = ends.count
                ends.append(block.end)
            }
            open.append(block)
        }
        close()
        blocks = placed
        hours = min(7, Int(placed.map(\.start).min() ?? 7)) ..< max(21, Int((placed.map(\.end).max() ?? 21).rounded(.up)))
    }

    /// A moment as hours of `day`, as its clock shows them: 0 before it, 24 after.
    static func hour(_ date: Date, on day: Date) -> Double {
        let calendar = Calendar.days
        let start = calendar.startOfDay(for: day)
        guard date > start else { return 0 }
        guard calendar.isDate(date, inSameDayAs: day) else { return 24 }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }
}
