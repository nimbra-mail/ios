import SwiftUI

/// A day on its hours. A tap on an empty hour adds an event there, one on an event opens it,
/// and a finger across goes to the day before or after.
struct DayTimeline: View {
    @Environment(AppModel.self) private var app
    let day: Date
    let layout: DayLayout
    /// The hour to have in sight, and a count of the times it is asked for.
    let focus: Double
    let jumps: Int
    let open: (CalendarBook.Entry) -> Void
    let add: (Date) -> Void
    let step: (Int) -> Void
    @State private var position = ScrollPosition()

    static let hourHeight: CGFloat = 58
    /// The hours' names, and the gap after them.
    static let labelWidth: CGFloat = 58
    private static let top: CGFloat = 8
    /// A finger that went this far across changes the day.
    private static let swipe: CGFloat = 60

    var body: some View {
        ScrollView {
            GeometryReader { proxy in
                let width = max(0, proxy.size.width - Self.labelWidth)
                ZStack(alignment: .topLeading) {
                    ForEach(layout.hours, id: \.self) { hour in slot(hour) }
                    ForEach(layout.blocks) { block in
                        EventBlock(block: block, height: height(block), isPast: block.entry.end <= app.clock.now()) { open(block.entry) }
                            .frame(width: max(0, width / CGFloat(block.columns) - 3), height: height(block))
                            .offset(x: Self.labelWidth + width * CGFloat(block.column) / CGFloat(block.columns), y: y(block.start) + 1)
                    }
                    if day == app.today { now }
                }
            }
            .frame(height: CGFloat(layout.hours.count) * Self.hourHeight + Self.top)
            .padding(.horizontal, FloatingChrome.margin)
            .padding(.bottom, TabBarGeometry.height + 2 * TabBarGeometry.bottomGap)
        }
        .scrollPosition($position)
        .refreshable { await app.loadCalendar(again: true) }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                let across = value.translation.width
                guard abs(across) > Self.swipe, abs(across) > 2 * abs(value.translation.height) else { return }
                step(across < 0 ? 1 : -1)
            }
        )
        .onChange(of: jumps, initial: true) { position.scrollTo(y: max(0, y(focus - 1))) }
        // The events came after the page.
        .onChange(of: layout.blocks.isEmpty) { if !layout.blocks.isEmpty { position.scrollTo(y: max(0, y(focus - 1))) } }
        .accessibilityAction(named: Text("Day after")) { step(1) }
        .accessibilityAction(named: Text("Day before")) { step(-1) }
    }

    private func y(_ hour: Double) -> CGFloat { CGFloat(hour - Double(layout.hours.lowerBound)) * Self.hourHeight + Self.top }

    private func height(_ block: DayLayout.Block) -> CGFloat { CGFloat(block.end - block.start) * Self.hourHeight - 2 }

    private func slot(_ hour: Int) -> some View {
        let start = Calendar.days.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        return Button { add(start) } label: {
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: CalendarWords.hour(start))
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.labelWidth - 8, alignment: .leading)
                    .offset(y: -8)
                Rectangle()
                    .fill(Color.borderSubtle)
                    .frame(height: 1)
                    .padding(.leading, 8)
            }
            .frame(height: Self.hourHeight, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: y(Double(hour)))
        .accessibilityLabel(Text(verbatim: String(localized: "New event") + ", " + CalendarWords.time(start)))
    }

    private var now: some View {
        TimelineView(.everyMinute) { _ in
            let hour = DayLayout.hour(app.clock.now(), on: day)
            if hour >= Double(layout.hours.lowerBound), hour <= Double(layout.hours.upperBound) {
                HStack(spacing: 0) {
                    Circle().fill(Color.accentRose).frame(width: 8, height: 8)
                    Rectangle().fill(Color.accentRose).frame(height: 2)
                }
                .offset(x: Self.labelWidth - 9, y: y(hour) - 4)
                .padding(.trailing, Self.labelWidth - 9)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
