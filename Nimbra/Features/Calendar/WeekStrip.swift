import SwiftUI

/// The week of the day shown, from Monday, between the arrows to the weeks around it.
struct WeekStrip: View {
    @Environment(AppModel.self) private var app
    let pick: (Date) -> Void

    var body: some View {
        let days = Calendar.days
        let start = days.dateInterval(of: .weekOfYear, for: app.calendar.day)?.start ?? app.calendar.day
        HStack(spacing: 0) {
            arrow(.back, "Week before", by: -7)
            ForEach(0..<7, id: \.self) { index in
                if let day = days.date(byAdding: .day, value: index, to: start) {
                    DayButton(day: day, showsWeekday: true, pick: pick)
                }
            }
            arrow(.next, "Week after", by: 7)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
        // Seven days across: they grow only so far.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func arrow(_ icon: NimbraIcon, _ label: LocalizedStringKey, by count: Int) -> some View {
        Button {
            if let day = Calendar.days.date(byAdding: .day, value: count, to: app.calendar.day) { pick(day) }
        } label: {
            Icon(icon, size: 16)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 30, height: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
