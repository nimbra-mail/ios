import SwiftUI

/// A month, week by week from Monday, with the days around it greyer. Picking one shows it.
struct MonthGrid: View {
    let month: Date
    let pick: (Date) -> Void

    var body: some View {
        let days = Self.days(of: month)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, name in
                Text(verbatim: name)
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
                    .accessibilityHidden(true)
            }
            ForEach(days, id: \.self) { day in
                DayButton(day: day, isOutside: !Calendar.days.isDate(day, equalTo: month, toGranularity: .month), pick: pick)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Their first letters, from Monday.
    private var weekdays: [String] {
        let names = Calendar.days.veryShortStandaloneWeekdaySymbols
        return Array(names[1...]) + [names[0]]
    }

    /// Whole weeks, from the Monday on or before the 1st.
    nonisolated static func days(of month: Date) -> [Date] {
        let calendar = Calendar.days
        guard let whole = calendar.dateInterval(of: .month, for: month),
              let start = calendar.dateInterval(of: .weekOfYear, for: whole.start)?.start else { return [] }
        var days: [Date] = []
        var day = start
        while day < whole.end || days.count % 7 != 0 {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }
}
