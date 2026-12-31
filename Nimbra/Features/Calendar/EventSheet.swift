import NimbraCore
import SwiftUI

/// An event: when and whether it fits, the answer to give, and all that is known of it. One
/// of the user's own can be changed or deleted from here.
struct EventSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let key: EventKey
    let edit: (CalendarEvent) -> Void
    let propose: (CalendarEvent) -> Void
    @State private var height: CGFloat = 420
    @State private var deleting: [EventTimes] = []
    @State private var asksToDelete = false

    /// Joining is offered from a quarter of an hour before.
    private static let soon: TimeInterval = 15 * 60

    var body: some View {
        ScrollView {
            if let event = app.calendar.book.events.first(where: { $0.key == key }) {
                VStack(alignment: .leading, spacing: 0) { content(event) }
                    .padding(.horizontal, 20)
                    .padding(.top, 30)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetFits(height)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        // Deleted, or another event once its provider has it.
        .onChange(of: app.calendar.book.events.contains { $0.key == key }) { _, isThere in
            if !isThere { dismiss() }
        }
    }

    @ViewBuilder
    private func content(_ event: CalendarEvent) -> some View {
        Text(verbatim: AppModel.eventTitle(event.title))
            .nimbraText(.subject)
            .foregroundStyle(Color.textPrimary)
            .accessibilityAddTraits(.isHeader)
        Text(verbatim: CalendarWords.when(event))
            .nimbraText(.subhead)
            .foregroundStyle(Color.textSecondary)
            .padding(.top, 4)
        if event.answer != .no, event.end.date > app.clock.now(), event.isWaiting || hasClash(event) {
            FreeLine(event: event).padding(.top, 4)
        }
        if let link = event.join.flatMap(URL.init(string:)), isSoon(event) {
            Link(destination: link) {
                Text("Join")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.brandButton, in: .rect(cornerRadius: 14))
            }
            .padding(.top, 16)
        }
        if let host = event.host, app.canAnswer(event) {
            Text("\(host.shownName) invites you")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textTertiary)
                .padding(.top, 18)
                .padding(.bottom, 8)
            EventAnswers(event: event)
        }
        facts(event).padding(.top, 14)
        actions(event)
    }

    private func hasClash(_ event: CalendarEvent) -> Bool {
        app.calendar.askedFor[event.uid] != nil || !app.calendar.book.clashes(with: event).isEmpty
    }

    private func isSoon(_ event: CalendarEvent) -> Bool {
        let now = app.clock.now()
        return event.start.date.timeIntervalSince(now) < Self.soon && event.end.date > now
    }

    // MARK: What is known

    @ViewBuilder
    private func facts(_ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !event.place.isEmpty {
                fact(.link) {
                    if let url = Self.webLink(event.place) {
                        Link(event.place, destination: url).lineLimit(2)
                    } else {
                        Text(verbatim: event.place)
                    }
                }
            }
            if let link = event.join.flatMap(URL.init(string:)), !isSoon(event), Self.webLink(event.place) != link {
                fact(.link) { Link("Join", destination: link) }
            }
            if let calendar = app.calendar.calendar(of: event) {
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(Color(calendar: event.color ?? calendar.color)).frame(width: 12, height: 12)
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: calendar.name).nimbraText(.subhead).foregroundStyle(Color.textPrimary)
                        if let email = app.calendar.accounts.first(where: { $0.id == event.accountId })?.email, email != calendar.name {
                            Text(verbatim: email).nimbraText(.footnote).foregroundStyle(Color.textTertiary)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            if !event.notes.isEmpty {
                fact(.fileText) { Text(verbatim: event.notes).textSelection(.enabled) }
            }
            ForEach(event.guests, id: \.email) { guest in
                HStack(spacing: 12) {
                    SenderAvatar(person: Person(name: guest.name, email: guest.email), authenticity: app.vouched(guest.email), size: 28)
                    Text(verbatim: guest.shownName)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(guest.answer.title)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func fact(_ icon: NimbraIcon, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Icon(icon).foregroundStyle(Color.textTertiary)
            content()
                .nimbraText(.subhead)
                .foregroundStyle(Color.textPrimary)
                .tint(Color.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }

    /// A place that is an address on the web, to open; anything else is only words.
    private static func webLink(_ place: String) -> URL? {
        let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !place.contains(where: \.isWhitespace), let url = URL(string: place),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return nil }
        return url
    }

    // MARK: What can be done

    @ViewBuilder
    private func actions(_ event: CalendarEvent) -> some View {
        if event.canChange {
            HStack(spacing: 10) {
                button(.pencil, "Edit", .textPrimary) { edit(event) }
                button(.trash, "Delete", .accentRose) {
                    Task {
                        deleting = await app.times(of: event)
                        if deleting.count > 1 { asksToDelete = true } else { delete(event, deleting.first ?? .this) }
                    }
                }
                .confirmationDialog("Which ones?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    ForEach(deleting, id: \.self) { times in
                        Button(role: .destructive) { delete(event, times) } label: { Text(times.title) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
            .padding(.top, 16)
        } else if event.host != nil, event.isWaiting, app.calendar.askedFor[event.uid] == nil, !event.isAllDay, hasClash(event) {
            SecondaryButton("Ask \(event.host?.shortName ?? "") for another time") { propose(event) }
                .padding(.top, 16)
        }
    }

    private func delete(_ event: CalendarEvent, _ times: EventTimes) {
        dismiss()
        app.delete(event, times: times)
    }

    private func button(_ icon: NimbraIcon, _ title: LocalizedStringKey, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(icon, size: 18)
                Text(title).nimbraText(.subheadMedium).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 48)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderStrong))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

extension EventAnswer {
    /// As it is said beside a guest.
    var title: LocalizedStringResource {
        switch self {
        case .yes: "Yes"
        case .maybe: "Maybe"
        case .no: "No"
        case .waiting: "Waiting"
        }
    }
}

extension EventTimes {
    var title: LocalizedStringResource {
        switch self {
        case .this: "This one"
        case .following: "This one and the following"
        case .all: "All of them"
        }
    }
}
