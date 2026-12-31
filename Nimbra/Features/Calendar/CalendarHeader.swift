import SwiftUI

/// The calendar's top bar: back to the mail (or to the email it was opened from), the month
/// with the day under it, which opens the month's grid, and the calendars shown.
struct CalendarHeader: View {
    @Environment(AppModel.self) private var app
    @Binding var month: Date?
    let isConnected: Bool
    let close: () -> Void
    let calendars: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            GlassIconButton(
                icon: app.calendar.invitation == nil ? .inbox : .back,
                label: app.calendar.invitation == nil ? "Mail" : "Back", action: close
            )
            Spacer(minLength: 0)
            if month != nil { arrow(.back, "Month before", by: -1) }
            title
            if month != nil { arrow(.next, "Month after", by: 1) }
            Spacer(minLength: 0)
            if isConnected {
                GlassIconButton(icon: .list, label: "Calendars shown", action: calendars)
            } else {
                Color.clear.frame(width: GlassIconButton.size, height: GlassIconButton.size)
            }
        }
        .padding(.horizontal, FloatingChrome.margin)
        .padding(.bottom, 8)
    }

    private var title: some View {
        let day = app.calendar.day
        return Button {
            withAnimation(.smooth(duration: 0.25)) { month = month == nil ? day : nil }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Text(verbatim: CalendarWords.month(month ?? day, today: app.today))
                        .nimbraText(.headline)
                    Icon(month == nil ? .down : .up, size: 16)
                }
                .foregroundStyle(Color.textPrimary)
                if month == nil {
                    Text(verbatim: CalendarWords.underMonth(day, today: app.today))
                        .textCase(.uppercase)
                        .nimbraText(.overline)
                        .foregroundStyle(Color.textTertiary)
                        .minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isConnected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(month == nil ? Text("Month") : Text("Week"))
    }

    private func arrow(_ icon: NimbraIcon, _ label: LocalizedStringKey, by months: Int) -> some View {
        Button {
            month = month.flatMap { Calendar.days.date(byAdding: .month, value: months, to: $0) }
        } label: {
            Icon(icon, size: 18)
                .foregroundStyle(Color.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
