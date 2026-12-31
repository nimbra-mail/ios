import SwiftUI

/// A day in the week's strip or the month's grid: its number, filled when it is the one shown
/// and in the accent when it is today, with a dot for each calendar that has something then.
struct DayButton: View {
    @Environment(AppModel.self) private var app
    let day: Date
    /// Its weekday over it, in the strip.
    var showsWeekday = false
    /// Of the month before or after the one shown.
    var isOutside = false
    let pick: (Date) -> Void

    private static let mostDots = 3
    private static let circle: CGFloat = 34

    var body: some View {
        let isShown = day == app.calendar.day
        let isToday = day == app.today
        let colors = colors
        let count = app.calendar.book.entries(on: day).count
        Button { pick(day) } label: {
            VStack(spacing: 3) {
                if showsWeekday {
                    Text(day, format: .dateTime.weekday(.abbreviated))
                        .nimbraText(.caption)
                        .foregroundStyle(Color.textTertiary)
                        .minimumScaleFactor(0.7)
                }
                Text(day, format: .dateTime.day())
                    .nimbraText(isShown || isToday ? .sender : .body)
                    .foregroundStyle(isShown ? Color.onAccent : isToday ? Color.accent : isOutside ? Color.textFaint : Color.textPrimary)
                    .frame(width: Self.circle, height: Self.circle)
                    .background { if isShown { Circle().fill(Color.accent) } }
                HStack(spacing: 3) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
                .opacity(isOutside ? 0.5 : 1)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: CalendarWords.day(day)))
        .accessibilityValue(count == 0 ? Text("No events") : Text("\(count) events"))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private var colors: [Color] {
        var seen: [UInt32?] = []
        for entry in app.calendar.book.entries(on: day) where !entry.isBusy && !seen.contains(entry.color) {
            seen.append(entry.color)
            if seen.count == Self.mostDots { break }
        }
        return seen.map(Color.init(calendar:))
    }
}

extension Color {
    /// A calendar's colour as its provider gives it (`0xRRGGBB`); the accent without one.
    init(calendar color: UInt32?) {
        guard let color else {
            self = .accent
            return
        }
        self.init(
            .sRGB, red: Double(color >> 16 & 0xFF) / 255, green: Double(color >> 8 & 0xFF) / 255, blue: Double(color & 0xFF) / 255
        )
    }
}
