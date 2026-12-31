import NimbraCore
import SwiftUI

/// A meeting's invitation in the email it came with: whether the user is free then, their
/// answer, the day it falls on, and another time to ask for when something is in the way.
/// What it says of the time is the calendar's copy, which has every later change.
struct InvitationCard: View {
    @Environment(AppModel.self) private var app
    let message: Message
    let thread: MailThread.ID
    @State private var invite: CalendarInvite?
    @State private var isLookedUp = false
    @State private var proposing: Proposal?
    @State private var asking: (time: TimeStretch, event: CalendarEvent, from: Account.ID?)?
    /// Search is a sheet over the calendar's page: the day opens over it.
    @State private var showsDay = false

    private struct Proposal: Identifiable {
        let event: CalendarEvent
        var id: EventKey { event.key }
    }

    private var file: Attachment? {
        message.attachments.first { CalendarInvite.isInvite(name: $0.name, mime: $0.mime) }
    }

    var body: some View {
        Group {
            if let invite {
                card(invite)
            } else if file != nil {
                // Something for the task below to run on.
                Color.clear.frame(height: 0)
            }
        }
        .task(id: file) {
            guard let file, invite == nil, let read = await app.invitation(in: file, of: thread), read.asks else { return }
            invite = read
            await app.lookUp(read, in: message, of: thread.account)
            isLookedUp = true
        }
        .sheet(item: $proposing, onDismiss: ask) { proposal in
            OtherTimesSheet(event: proposal.event) { asking = ($0, proposal.event, $1) }
        }
        .fullScreenCover(isPresented: $showsDay) {
            CalendarPage {
                app.closeCalendar()
                showsDay = false
            }
        }
    }

    private func card(_ invite: CalendarInvite) -> some View {
        // Once it is found, all that is said is the calendar's: the email could say anything.
        let event = app.event(for: invite, in: message, of: thread.account)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: AppModel.eventTitle(event?.title ?? invite.title))
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text(verbatim: event.map(CalendarWords.when) ?? invite.when)
                .nimbraText(.subhead)
                .foregroundStyle(Color.textPrimary)
                .padding(.top, 4)
            if let place = event?.place ?? invite.location, !place.isEmpty {
                Text(verbatim: place)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(2)
                    .padding(.top, 2)
            }
            if let event {
                answers(event, times: invite.recurrence == nil ? .all : .this)
            } else if app.calendar.isRead, !isConnected(invite) {
                Text("Connect your calendar to see if you’re free, and to answer.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.top, 6)
                link("Connect") { app.openCalendar() }
            } else if !isLookedUp {
                Text("Loading…")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.top, 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.borderStrong))
    }

    /// The calendar of the address it came to is connected.
    private func isConnected(_ invite: CalendarInvite) -> Bool {
        // Which address that is cannot be told: connecting one would not help.
        app.invited(by: invite, in: message, of: thread.account) == nil || !app.calendars(for: invite, in: message, of: thread.account).isEmpty
    }

    @ViewBuilder
    private func answers(_ event: CalendarEvent, times: EventTimes) -> some View {
        let isOver = event.end.date <= app.clock.now()
        if !isOver { FreeLine(event: event).padding(.top, 4) }
        if event.series != nil {
            Text(times == .all ? "This meeting repeats. Your answer is for every time." : "This meeting repeats. Your answer is for this time only.")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
                .padding(.top, 6)
        }
        if app.canAnswer(event) {
            EventAnswers(event: event, times: event.series == nil ? .this : times)
                .padding(.top, 14)
        }
        HStack(spacing: 12) {
            link("Show the day") {
                app.openCalendar(for: event)
                // Under Search's sheet, it would not be seen.
                if app.isSearching {
                    app.calendar.isOpen = false
                    showsDay = true
                }
            }
            Spacer(minLength: 0)
            if !isOver, event.host != nil, app.calendar.askedFor[event.uid] == nil, !app.calendar.book.clashes(with: event).isEmpty {
                link("Ask \(event.host?.shortName ?? "") for another time") { proposing = Proposal(event: event) }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, -10)
    }

    private func link(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func ask() {
        guard let asking else { return }
        self.asking = nil
        Task { await app.ask(for: asking.time, of: asking.event, from: asking.from) }
    }
}
