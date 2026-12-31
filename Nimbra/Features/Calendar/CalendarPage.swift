import NimbraCore
import SwiftUI

/// The calendar, a page of its own in place of the mail: a day on its hours, with its week
/// over it, and a bar with what the calendar does (`CalendarBar`). Opened from an email's
/// invitation, it goes back to that email, and the bar answers the invitation.
struct CalendarPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Back to where it was opened from.
    let close: () -> Void
    @State private var sheet: CalendarSheet?
    /// The month looked at while its grid is open.
    @State private var month: Date?
    /// Which way the day shown last moved.
    @State private var goesBack = false
    /// The time picked to ask for, once its sheet has gone.
    @State private var asking: (time: TimeStretch, event: CalendarEvent, from: Account.ID?)?

    private var state: CalendarState { app.calendar }

    var body: some View {
        VStack(spacing: 0) {
            CalendarHeader(month: $month, isConnected: isConnected, close: close) { sheet = .calendars }
            if isConnected {
                notices
                if let month {
                    MonthGrid(month: month, pick: show)
                        .transition(.opacity)
                } else {
                    WeekStrip(pick: show)
                        .transition(.opacity)
                }
                day
            } else if state.isRead {
                CalendarConnectView()
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.bgList.ignoresSafeArea())
        .overlay { foot }
        .accessibilityAction(.escape, close)
        .task { await app.loadCalendar() }
        .onChange(of: state.jumps) { month = nil }
        .sheet(item: $sheet, onDismiss: askForAnotherTime) { sheet in
            switch sheet {
            case .event(let key): EventSheet(key: key, edit: { self.sheet = .edit($0) }, propose: { self.sheet = .otherTimes($0) })
            case .new(let start): EventForm(start: start)
            case .edit(let event): EventForm(event: event)
            case .otherTimes(let event): OtherTimesSheet(event: event) { asking = ($0, event, $1) }
            case .calendars: CalendarsSheet()
            }
        }
        #if DEBUG
        // `-CalendarSheet new|event|calendars|month`, for screenshots.
        .task {
            guard let demo = DemoLaunch.string("CalendarSheet") else { return }
            try? await Task.sleep(for: .seconds(1))
            switch demo {
            case "new": add()
            case "calendars": sheet = .calendars
            case "month": month = state.day
            case "event": sheet = state.book.entries(on: state.day).first { !$0.event.guests.isEmpty }.map { .event($0.id) }
            default: break
            }
        }
        #endif
    }

    private var isConnected: Bool { !state.accounts.isEmpty }

    // MARK: The day

    @ViewBuilder
    private var day: some View {
        let entries = state.book.entries(on: state.day)
        let layout = DayLayout(entries, on: state.day)
        if !layout.allDay.isEmpty {
            AllDayRow(entries: layout.allDay) { sheet = .event($0.id) }
        }
        if let event = app.openInvitation, falls(event) { InvitationLine(event: event) }
        if !state.isKnown {
            CalendarLoading()
        } else {
            if entries.isEmpty, app.knowsCalendar(state.day, state.day) {
                Text("Nothing planned. Tap an hour to add an event.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, FloatingChrome.margin + DayTimeline.labelWidth)
                    .padding(.trailing, FloatingChrome.margin)
                    .padding(.bottom, 8)
            }
            DayTimeline(day: state.day, layout: layout, focus: focus(layout), jumps: state.jumps) {
                sheet = .event($0.id)
            } add: {
                sheet = .new($0)
            } step: { days in
                go(to: state.day.addingTimeInterval(TimeInterval(days))) { app.stepDay(days) }
            }
            .id(state.day)
            .transition(reduceMotion ? .opacity : .push(from: goesBack ? .leading : .trailing))
        }
    }

    private func falls(_ event: CalendarEvent) -> Bool {
        state.book.entries(on: state.day).contains { $0.id == event.key }
    }

    /// The hour to have in sight: about one before what comes next.
    private func focus(_ layout: DayLayout) -> Double {
        if let focus = state.focus { return DayLayout.hour(focus, on: state.day) }
        let now = app.clock.now()
        guard state.day == app.today else { return layout.blocks.first?.start ?? 9 }
        return layout.blocks.first { $0.entry.end > now }?.start ?? DayLayout.hour(now, on: state.day)
    }

    /// Another day, from the strip or the month.
    private func show(_ day: Date) { go(to: day) { app.showDay(day) } }

    /// Moves on the next turn of the run loop: the page that leaves has to know which way first.
    private func go(to day: Date, _ change: @escaping () -> Void) {
        goesBack = day < state.day
        Task { withAnimation(.smooth(duration: 0.28)) { change() } }
    }

    // MARK: What to know

    @ViewBuilder
    private var notices: some View {
        let troubles = state.accounts.compactMap { account in state.troubles[account.id].map { (account, $0) } }
        if troubles.contains(where: { if case .Offline = $0.1 { true } else { false } }) {
            CalendarNotice(icon: .wifiOff, text: Text(verbatim: CalendarError.Offline.words))
        }
        ForEach(troubles.filter { if case .Offline = $0.1 { false } else { true } }, id: \.0.id) { account, trouble in
            Button { sheet = .calendars } label: {
                CalendarNotice(icon: .alert, text: Text(verbatim: "\(account.email): \(trouble.words)"))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: The bar

    private var foot: some View {
        VStack(spacing: 12) {
            if !app.windowToasts.isEmpty { ToastStack(bottomGap: 0, maxWidth: 560) }
            if isConnected {
                Group {
                    if let event = app.openInvitation, app.canAnswer(event) {
                        AnswerBar(event: event)
                    } else {
                        CalendarBar(isOnToday: state.day == app.today && month == nil, today: today, add: add)
                    }
                }
                .padding(.horizontal, TabBarGeometry.margin)
                .frame(maxWidth: 560)
            }
        }
        .padding(.bottom, TabBarGeometry.bottomGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .animation(.smooth(duration: 0.25), value: app.windowToasts)
    }

    private func today() {
        month = nil
        show(app.today)
    }

    /// A new event on the day shown, at the next whole hour, or ten on another day.
    private func add() {
        let days = Calendar.days
        let now = app.clock.now()
        let hour = state.day == app.today ? min(days.component(.hour, from: now) + 1, 23) : 10
        sheet = .new(days.date(bySettingHour: hour, minute: 0, second: 0, of: state.day) ?? now)
    }

    private func askForAnotherTime() {
        guard let asking else { return }
        self.asking = nil
        Task { await app.ask(for: asking.time, of: asking.event, from: asking.from) }
    }
}
