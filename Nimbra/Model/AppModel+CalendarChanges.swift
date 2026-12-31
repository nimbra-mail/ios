import Foundation
import NimbraCore

/// Answers, new events and changes to them. Each shows at once and waits out the undo time of
/// Preferences before its provider hears of it, as a message does, so nobody is told of what
/// was taken back. What waits goes at once when the app leaves the front.
extension AppModel {
    // MARK: What the page asks for

    func answer(_ event: CalendarEvent, _ answer: EventAnswer, times: EventTimes = .this) {
        guard event.answer != answer, canAnswer(event), isOnlineForCalendar() else { return }
        // Another answer to the same takes the place of one still waiting.
        calendar.changes.removeAll { change in
            guard case .answer(let other, _, let its) = change.kind, !change.isSending else { return false }
            return other.key == event.key && its == times
        }
        let name = event.organizer.map(\.shortName) ?? ""
        let text = switch answer {
        case .yes: name.isEmpty ? String(localized: "Answered") : String(localized: "\(name) gets your yes")
        case .maybe: name.isEmpty ? String(localized: "Answered") : String(localized: "\(name) gets your maybe")
        case .no: name.isEmpty ? String(localized: "Answered") : String(localized: "\(name) gets your no")
        case .waiting: String(localized: "Answered")
        }
        calendar.askedFor[event.uid] = nil
        hold(CalendarChange(kind: .answer(event, answer, times)), saying: text)
    }

    func create(_ draft: EventDraft, in info: CalendarInfo) {
        guard isOnlineForCalendar() else { return }
        let title = Self.eventTitle(draft.title)
        let text = switch draft.guests.count {
        case 0: String(localized: "\(title) added")
        case 1: String(localized: "\(draft.guests[0].shortName) invited")
        default: String(localized: "\(draft.guests.count) people invited")
        }
        hold(CalendarChange(kind: .create(draft, in: info)), saying: text)
    }

    func change(_ event: CalendarEvent, to draft: EventDraft, times: EventTimes = .this) {
        guard draft != event.draft, isOnlineForCalendar() else { return }
        hold(CalendarChange(kind: .update(event, draft, times)), saying: String(localized: "\(Self.eventTitle(draft.title)) saved"))
    }

    func delete(_ event: CalendarEvent, times: EventTimes = .this) {
        guard isOnlineForCalendar() else { return }
        let text = event.mine && !event.guests.isEmpty
            ? String(localized: "Deleted. Its guests are told it is cancelled.")
            : String(localized: "\(Self.eventTitle(event.title)) deleted")
        hold(CalendarChange(kind: .delete(event, times)), saying: text)
    }

    /// Which times of a repeating event can be deleted, or changed to `draft`: only this one
    /// for an event that is there once.
    func times(of event: CalendarEvent, changedTo draft: EventDraft? = nil) async -> [EventTimes] {
        guard let host, event.series != nil else { return [.this] }
        let times = try? await host.calendar { engine in
            if let draft { try engine.eventUpdateTimes(event: event, draft: draft) } else { try engine.eventDeleteTimes(event: event) }
        }
        return times ?? [.this]
    }

    static func eventTitle(_ title: String) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "No title") : title
    }

    /// A change is not kept for later: with no network it is refused at once, and said.
    private func isOnlineForCalendar() -> Bool {
        if !hasNetwork { show(Toast(icon: .alert, text: CalendarError.Offline.changeWords, duration: Toast.telling)) }
        return hasNetwork
    }

    // MARK: Holding

    /// Shows a change and holds it for the undo time, with Undo in the toast.
    private func hold(_ change: CalendarChange, saying text: String) {
        // One change of an event after another: the first goes now, so the next is made on it.
        for other in calendar.changes where other.touches(change) { handOver(other.id) }
        calendar.changes.append(change)
        arrangeCalendar()
        let wait = max(0, Int(preferences.undoSendSeconds))
        if wait > 0 {
            show(Toast(icon: .calendar, text: text, duration: .seconds(wait)), undo: { [weak self] in self?.takeBack(change.id) })
        } else {
            show(Toast(icon: .calendar, text: text))
        }
        Task {
            if wait > 0 { try? await clock.sleep(.seconds(wait)) }
            await sendCalendarChange(change.id)
        }
    }

    /// Undo: the provider never hears of it. Not once it was asked.
    private func takeBack(_ id: CalendarChange.ID) {
        guard let change = calendar.changes.first(where: { $0.id == id }) else { return }
        guard !change.isSending else {
            show(Toast(icon: .alert, text: String(localized: "Too late to undo: the calendar has it already."), duration: Toast.telling))
            return
        }
        calendar.changes.removeAll { $0.id == id }
        arrangeCalendar()
    }

    // MARK: Sending

    /// Hands every change still waiting to its provider, and waits for those on their way: the
    /// app leaves the front, or an account does. Nothing is read before all were asked for.
    func sendCalendarChanges(of account: String? = nil) async {
        let sending = calendar.changes.filter { account == nil || $0.account == account }.compactMap { handOver($0.id) }
        for one in sending { await one.value }
    }

    /// Reads again the accounts whose provider took a change, once it has them all.
    func readChangedCalendars() async {
        let busy = Set(calendar.changes.filter { calendar.sending[$0.id] != nil }.map(\.account))
        let accounts = calendar.changed.subtracting(busy)
        calendar.changed.subtract(accounts)
        await withTaskGroup(of: Void.self) { group in
            for account in accounts { group.addTask { await self.readCalendar(account) } }
        }
    }

    private func sendCalendarChange(_ id: CalendarChange.ID) async {
        await handOver(id)?.value
        await readChangedCalendars()
    }

    /// Starts handing one over, after every earlier change to the same event or its series: the
    /// provider has them in the order they were made.
    @discardableResult
    private func handOver(_ id: CalendarChange.ID) -> Task<Void, Never>? {
        if let sending = calendar.sending[id] { return sending }
        guard let index = calendar.changes.firstIndex(where: { $0.id == id }) else { return nil }
        let change = calendar.changes[index]
        let before = calendar.changes[..<index].filter { $0.touches(change) }.compactMap { handOver($0.id) }
        let task = Task {
            for one in before { await one.value }
            await self.ask(for: id)
            self.calendar.sending[id] = nil
        }
        calendar.sending[id] = task
        return task
    }

    /// Asks its provider for one. What it does not take goes back as it was, and a toast says why.
    private func ask(for id: CalendarChange.ID) async {
        // Taken back while it waited for its turn.
        guard let host, let index = calendar.changes.firstIndex(where: { $0.id == id }) else { return }
        calendar.changes[index].isSending = true
        let change = calendar.changes[index]
        nextRevision(change.account)
        var refused: CalendarError?
        var saved: CalendarEvent?
        do throws(CalendarError) {
            saved = try await host.calendar { engine in
                switch change.kind {
                case .create(let draft, let info):
                    return try engine.createEvent(accountId: info.accountId, calendarId: info.id, draft: draft)
                case .update(let event, let draft, let times):
                    return try engine.updateEvent(event: event, draft: draft, times: times)
                case .delete(let event, let times):
                    try engine.deleteEvent(event: event, times: times)
                case .answer(let event, let answer, let times):
                    try engine.answerEvent(event: event, answer: answer, times: times)
                }
                return nil
            }
        } catch {
            refused = error
        }
        // What was read meanwhile may not have it.
        nextRevision(change.account)
        calendar.changes.removeAll { $0.id == id }
        calendar.changed.insert(change.account)
        if refused == nil, var events = calendar.agendas[change.account]?.events {
            events = change.applied(to: events)
            if let saved {
                let old = change.event?.key.event ?? change.draft?.key
                events.removeAll { $0.key == saved.key || $0.id == old && $0.calendarId == saved.calendarId }
                events.append(saved)
            }
            calendar.agendas[change.account]?.events = events
        }
        arrangeCalendar()
        if let refused {
            show(Toast(icon: .alert, text: refused.changeWords, duration: Toast.telling))
            if case .SignedOut = refused { calendar.troubles[change.account] = refused }
        } else if let saved, let words = leftOut(of: saved, asked: change) {
            show(Toast(icon: .alert, text: words, duration: Toast.telling))
        }
    }

    /// Whom the provider did not invite, though the change asked for it, or could not write to.
    private func leftOut(of saved: CalendarEvent, asked change: CalendarChange) -> String? {
        guard let draft = change.draft, let account = calendar.accounts.first(where: { $0.id == change.account }) else { return nil }
        let same = { (one: String, other: String) in one.caseInsensitiveCompare(other) == .orderedSame }
        let told = change.event?.guests.filter(\.unreached) ?? []
        let guests = draft.guests.filter { guest in
            !same(guest.email, account.email) && !same(guest.email, saved.organizer?.email ?? "") && !told.contains { same($0.email, guest.email) }
        }
        let missing = guests.filter { guest in !saved.guests.contains { same($0.email, guest.email) } }
        if !missing.isEmpty { return String(localized: "\(account.service.name) did not invite \(missing.map(\.shownName).formatted(.list(type: .and))).") }
        let unreached = guests.filter { guest in saved.guests.contains { same($0.email, guest.email) && $0.unreached } }
        guard !unreached.isEmpty else { return nil }
        return String(localized: "\(account.service.name) could not write to \(unreached.map(\.shownName).formatted(.list(type: .and))).")
    }

    // MARK: Another time

    /// The mail account that writes for an event's calendar: the one with its address, else the
    /// only one with an alias of it.
    func sender(for event: CalendarEvent) -> Account.ID? {
        guard let own = calendar.accounts.first(where: { $0.id == event.accountId })?.email else { return nil }
        if let account = accounts.first(where: { $0.email.caseInsensitiveCompare(own) == .orderedSame }) { return account.id }
        let others = accounts.filter { $0.alias(own) != nil }
        return others.count == 1 ? others[0].id : nil
    }

    /// An email to who invited, asking for another time, in the composer: the user reads it and
    /// sends it. The invitation waits for an answer meanwhile. `chosen`: the account the user
    /// picked to write from, when none has the calendar's address (`sender(for:)`).
    func ask(for time: TimeStretch, of event: CalendarEvent, from chosen: Account.ID? = nil) async {
        let own = sender(for: event)
        guard let host = event.host, let from = own ?? chosen, let account = account(from) else { return }
        let composer = Composer(kind: .new, from: from)
        // Exactly the address invited: the account's own has no alias.
        composer.alias = own == nil ? account.newMessageAlias : account.alias(calendar.accounts.first { $0.id == event.accountId }?.email)
        composer.applyAlwaysBcc(account.alwaysBcc)
        composer.to = [host.email]
        composer.subject = String(localized: "Could we move \(Self.eventTitle(event.title))?")
        let text = Self.askingWords(for: time, of: event, to: host)
        composer.text = text
        composer.written = textToHtml(text: text)
        composer.asks = Composer.AnotherTime(event: event.uid, time: time.start)
        composer.signature = await startingSignature(for: from, alias: composer.alias)
        await startProtected(composer)
        present(composer)
    }

    /// The email's words, as the Mac writes them.
    static func askingWords(for time: TimeStretch, of event: CalendarEvent, to guest: EventGuest) -> String {
        let hello = guest.firstName.isEmpty ? String(localized: "Hi,") : String(localized: "Hi \(guest.firstName),")
        let was = event.start.date
        let conflict = String(localized: "I have a conflict on \(CalendarWords.day(was)) at \(CalendarWords.time(was)).")
        let offer = Calendar.days.isDate(was, inSameDayAs: time.start)
            ? String(localized: "Can we move our meeting to \(CalendarWords.time(time.start))?")
            : String(localized: "Can we move our meeting to \(CalendarWords.day(time.start)) at \(CalendarWords.time(time.start))?")
        return [hello, "\(conflict) \(offer)", String(localized: "Thank you,")].joined(separator: "\n\n")
    }
}

nonisolated extension EventGuest {
    /// Their name, or their address without one.
    var shownName: String { name.isEmpty ? email : name }

    /// Their first name, as an email greets them; empty when only their address is known.
    var firstName: String { name.contains("@") ? "" : name.split(separator: " ").first.map(String.init) ?? "" }

    var shortName: String { firstName.isEmpty ? shownName : firstName }
}
