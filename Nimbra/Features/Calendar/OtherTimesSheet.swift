import NimbraCore
import SwiftUI

/// The user's free times near an invitation's, day by day. Picking one writes an email to who
/// invited, in the composer, to read before it goes.
struct OtherTimesSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let event: CalendarEvent
    /// The time, and the account to write from when the user had to say.
    let pick: (TimeStretch, Account.ID?) -> Void
    @State private var times: [TimeStretch]?
    /// Some calendar could not be read for all of the days looked at.
    @State private var isCut = false
    @State private var from: Account.ID?

    private nonisolated static let most = 40

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Another time", leading: .close) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Your next free times, all calendars checked")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                    if app.sender(for: event) == nil { sender }
                    if let times {
                        if isCut {
                            Text("Not all your calendars could be read for that day.")
                                .nimbraText(.footnote)
                                .foregroundStyle(Color.accentAmber)
                        } else if times.isEmpty {
                            Text("No time is free around then.")
                                .nimbraText(.body)
                                .foregroundStyle(Color.textPrimary)
                        }
                        ForEach(days(times), id: \.0) { day, times in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(verbatim: CalendarWords.dayTitle(day))
                                    .nimbraText(.headline)
                                    .foregroundStyle(Color.textPrimary)
                                    .accessibilityAddTraits(.isHeader)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
                                    ForEach(times, id: \.startMs) { chip($0) }
                                }
                            }
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .task {
            let now = app.clock.now()
            let looked = CalendarBook.daysLooked(at: event, after: now)
            await app.learnCalendar(looked.lowerBound, looked.upperBound)
            let (book, event) = (app.calendar.book, event)
            let found = await Task.detached { book.otherTimes(for: event, after: now, count: Self.most) }.value
            isCut = !app.knowsCalendar(looked.lowerBound, looked.upperBound)
            times = found.filter { app.knowsCalendar($0.start, $0.end) }
        }
    }

    /// No mail account has the calendar's address: the user says which one writes.
    private var sender: some View {
        GroupCard {
            PickerRow(title: "From", value: Text(verbatim: from.flatMap(app.account)?.email ?? ""), selection: $from, divider: false) {
                ForEach(app.accounts) { account in Text(verbatim: account.email).tag(Optional(account.id)) }
            }
        }
    }

    private var canPick: Bool { from != nil || app.sender(for: event) != nil }

    private func days(_ times: [TimeStretch]) -> [(Date, [TimeStretch])] {
        Dictionary(grouping: times) { Calendar.days.startOfDay(for: $0.start) }.sorted { $0.key < $1.key }
    }

    private func chip(_ time: TimeStretch) -> some View {
        Button {
            pick(time, from)
            dismiss()
        } label: {
            Text(verbatim: CalendarWords.time(time.start))
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.surfaceHover, in: .capsule)
                .overlay(Capsule().strokeBorder(Color.borderSubtle))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!canPick)
        .opacity(canPick ? 1 : 0.5)
    }
}
