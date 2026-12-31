import NimbraCore
import SwiftUI

/// A new event, or one of the user's to change. The title takes a whole sentence ("Lunch with
/// Ana tomorrow 1pm"): the day and the hours it says are filled in, and whether the user is
/// free then shows at once.
struct EventForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The one changed; nil: a new one.
    var event: CalendarEvent?
    @State private var title: String
    @State private var day: Date
    @State private var length: Int
    @State private var guests: [EventGuest]
    @State private var place: String
    @State private var video = false
    @State private var calendar: String?
    @State private var asks: (draft: EventDraft, times: [EventTimes])?
    @State private var isSaving = false
    /// There was no network to save it: what was typed stays.
    @State private var isOffline = false
    /// One a form, so a tap too many makes one event.
    @State private var key = newEventKey()
    @FocusState private var isTyping: Bool

    private static let lengths = [30, 60, 90, 120]

    init(start: Date) {
        _title = State(initialValue: "")
        _day = State(initialValue: start)
        _length = State(initialValue: 60)
        _guests = State(initialValue: [])
        _place = State(initialValue: "")
    }

    init(event: CalendarEvent) {
        self.event = event
        _title = State(initialValue: event.title)
        _day = State(initialValue: event.start.date)
        _length = State(initialValue: max(0, Int(event.end.date.timeIntervalSince(event.start.date) / 60)))
        _guests = State(initialValue: event.guests)
        _place = State(initialValue: event.place)
        _calendar = State(initialValue: event.calendarId)
    }

    private var end: Date { day.addingTimeInterval(TimeInterval(length * 60)) }

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar(event == nil ? "New event" : "Edit event", leading: .close) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupCard {
                        TextField("Title", text: $title, prompt: event == nil ? Text.fieldPrompt("Lunch with Ana tomorrow 1pm") : Text.fieldPrompt("Title"), axis: .vertical)
                            .nimbraText(.body)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1...3)
                            .focused($isTyping)
                            .submitLabel(.done)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                    }
                    when
                    if chosen?.invites != false {
                        EventGuestsField(guests: $guests, account: chosen?.accountId)
                    } else {
                        GroupFootnote("Guests cannot be invited from this calendar: its server does not write to them.")
                    }
                    details
                    if event != nil, !guests.isEmpty, chosen?.invites != false {
                        GroupFootnote("Its guests get an email about the change.")
                    }
                    PrimaryButton(button, action: save)
                        .disabled(isSaving || chosen == nil)
                    if isOffline, !app.hasNetwork {
                        GroupFootnote(Text(verbatim: CalendarError.Offline.changeWords).foregroundStyle(Color.accentAmber))
                    }
                    if chosen == nil {
                        GroupFootnote("None of your calendars can take a new event.")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .onAppear {
            if calendar == nil { calendar = usual.map(Self.tag) }
            if event == nil { isTyping = true }
        }
        .onChange(of: title) { if event == nil { read() } }
        .confirmationDialog("Change which ones?", isPresented: isAsking, titleVisibility: .visible) {
            ForEach(asks?.times ?? [], id: \.self) { times in
                Button { finish(times) } label: { Text(times.title) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var button: LocalizedStringKey {
        if event != nil { return "Save" }
        return guests.isEmpty ? "Create" : "Create and invite"
    }

    // MARK: When

    private var when: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupCard {
                DatePicker(selection: $day, displayedComponents: isAllDay ? .date : [.date, .hourAndMinute]) {
                    Text(isAllDay ? "Day" : "Starts").nimbraText(.body).foregroundStyle(Color.textPrimary)
                }
                .tint(Color.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            if !isAllDay {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(lengths, id: \.self) { minutes in
                            Button { length = minutes } label: {
                                ChipLabel(title: Text(verbatim: CalendarWords.length(minutes: minutes)), isSelected: length == minutes)
                                    .frame(minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(length == minutes ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Length"))
                free
            }
        }
    }

    /// One of whole days keeps them; it can only go to another day here.
    private var isAllDay: Bool { event?.isAllDay == true }

    private var lengths: [Int] {
        Self.lengths.contains(length) ? Self.lengths : (Self.lengths + [length]).sorted()
    }

    private var free: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(CalendarWords.dayTitle(day)), \(CalendarWords.time(day)) – \(CalendarWords.time(end))")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
            FreeWords(start: day, end: end, moving: event)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    /// Fills in what the title's sentence says.
    private func read() {
        let said = EventSentence(title, today: app.today)
        let days = Calendar.days
        let parts = days.dateComponents([.hour, .minute], from: day)
        let minutes = said.start ?? (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let date = said.day ?? days.startOfDay(for: day)
        if said.day != nil || said.start != nil {
            day = days.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date) ?? day
        }
        if let said = said.length { length = said }
    }

    // MARK: Where

    private var details: some View {
        GroupCard {
            if event == nil {
                PickerRow(title: "Calendar", value: Text(verbatim: chosen?.name ?? ""), selection: $calendar, divider: false) {
                    ForEach(app.calendar.accounts, id: \.id) { account in
                        Section(account.email) {
                            ForEach(writable.filter { $0.accountId == account.id }, id: \.id) { info in
                                Text(verbatim: info.name).tag(Optional(Self.tag(info)))
                            }
                        }
                    }
                }
            }
            FieldRow("Place or link", divider: event == nil) {
                TextField("Place or link", text: $place, prompt: Text.fieldPrompt("Optional"))
            }
            if event == nil, chosen?.video == true {
                Toggle(isOn: $video) {
                    Text("Add a video link").nimbraText(.body).foregroundStyle(Color.textPrimary)
                }
                .tint(Color.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
            }
        }
    }

    private var writable: [CalendarInfo] { app.calendar.calendars.filter(\.writable) }

    private static func tag(_ info: CalendarInfo) -> String { info.accountId + " " + info.id }

    private var chosen: CalendarInfo? {
        if let event { return app.calendar.calendar(of: event) }
        return writable.first { Self.tag($0) == calendar }
    }

    /// The Space shown's own calendar first, and one that shows.
    private var usual: CalendarInfo? {
        let shown = writable.filter { info in
            info.shown && (app.calendar.space == nil || app.space(ofCalendar: info.accountId) == app.calendar.space)
        }
        return shown.first(where: \.primary) ?? shown.first ?? writable.first(where: \.primary) ?? writable.first
    }

    // MARK: Saving

    private var draft: EventDraft {
        var draft = event?.draft ?? EventDraft(
            key: key, title: "", start: .at(ms: 0), end: .at(ms: 0), place: "", notes: "", guests: [], reminder: nil,
            free: false, markedPrivate: false, video: video
        )
        draft.title = event == nil ? EventSentence(title, today: app.today).title : title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isAllDay, let event {
            // Only another day: as many of them as before.
            let days = Calendar.days
            let count = days.dateComponents([.day], from: event.start.date, to: event.end.date).day ?? 1
            draft.start = .day(day: CalendarDay(day))
            draft.end = .day(day: CalendarDay(days.date(byAdding: .day, value: max(count, 1), to: days.startOfDay(for: day)) ?? end))
        } else {
            draft.start = EventTime(at: day)
            draft.end = EventTime(at: end)
        }
        draft.place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.guests = chosen?.invites == false ? event?.guests ?? [] : guests
        return draft
    }

    private var isAsking: Binding<Bool> {
        Binding { asks != nil } set: { if !$0 { asks = nil } }
    }

    private func save() {
        guard !isSaving, let chosen else { return }
        isOffline = !app.hasNetwork
        guard !isOffline else { return }
        let draft = draft
        guard let event else {
            dismiss()
            app.create(draft, in: chosen)
            app.showDay(draft.start.date, focus: draft.start.date)
            return
        }
        guard draft != event.draft else { return dismiss() }
        isSaving = true
        Task {
            let times = await app.times(of: event, changedTo: draft)
            isSaving = false
            if times.count > 1 {
                asks = (draft, times)
            } else {
                asks = (draft, times)
                finish(times.first ?? .this)
            }
        }
    }

    private func finish(_ times: EventTimes) {
        guard let event, let draft = asks?.draft else { return }
        asks = nil
        dismiss()
        app.change(event, to: draft, times: times)
        app.showDay(draft.start.date, focus: draft.start.date)
    }
}
