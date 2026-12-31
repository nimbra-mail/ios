import Foundation
import NimbraCore

/// The user's calendars, signed in to apart from the mail (`CalendarState`): reading them,
/// the page's day and Space, and connecting an account. Changes are in
/// `AppModel+CalendarChanges`.
///
/// What was kept shows at once, and each account is read at its provider after, for the months
/// around the day shown.
extension AppModel {
    // MARK: Opening the page

    /// The calendar in place of the mail, on today.
    func openCalendar() {
        calendar.invitation = nil
        calendar.focus = nil
        calendar.day = today
        calendar.jumps += 1
        calendar.isOpen = true
        Task { await loadCalendar() }
    }

    /// The day of an invitation, from its email, with its time in sight.
    func openCalendar(for event: CalendarEvent) {
        openCalendar()
        calendar.invitation = event.key
        // Its calendar may be another Space's than the one last shown there.
        if let space = calendar.space, space != self.space(ofCalendar: event.accountId) { showCalendarSpace(nil) }
        showDay(event.start.date, focus: event.start.date)
    }

    func closeCalendar() {
        calendar.isOpen = false
        calendar.invitation = nil
    }

    var today: Date { Calendar.days.startOfDay(for: clock.now()) }

    /// Shows a day; `focus`: the time to have in sight.
    func showDay(_ day: Date, focus: Date? = nil) {
        calendar.day = Calendar.days.startOfDay(for: day)
        calendar.focus = focus
        calendar.jumps += 1
        Task { await loadCalendar() }
    }

    /// The day after (1) or before (-1).
    func stepDay(_ days: Int) {
        guard let day = Calendar.days.date(byAdding: .day, value: days, to: calendar.day) else { return }
        showDay(day)
    }

    /// The invitation the day was opened for, as the page shows it now; nil when that is only
    /// Busy.
    var openInvitation: CalendarEvent? {
        calendar.invitation.flatMap(calendar.book.entry).flatMap { $0.isBusy ? nil : $0.event }
    }

    /// Its calendar takes an answer from here.
    func canAnswer(_ event: CalendarEvent) -> Bool { event.answer != nil && calendar.calendar(of: event)?.answers == true }

    /// Invitations still to answer.
    var calendarWaiting: Int { calendar.book.waiting(after: clock.now()).count }

    // MARK: Spaces

    /// The Space of a calendar account: its mail account's, by its address; nil for an address
    /// Nimbra has no mail of, whose events show in every Space.
    func space(ofCalendar account: String) -> String? {
        guard hasSpaces, let email = calendar.accounts.first(where: { $0.id == account })?.email else { return nil }
        return allAccounts.first { $0.isAddress(email) }?.space
    }

    /// The Space whose events show (nil: every one's). The others' only show as Busy.
    func showCalendarSpace(_ space: String?) {
        calendar.space = space
        arrangeCalendar()
    }

    // MARK: Reading

    /// An account is read again after this long.
    private static let freshFor: TimeInterval = 5 * 60

    /// Shows what was kept around the day shown, then reads each account that needs it; every
    /// one with `again`.
    func loadCalendar(again: Bool = false) async {
        guard let host else { return }
        let span = wantedSpan
        let isNew = span != calendar.span
        if isNew || !calendar.isRead {
            guard let kept = try? await host.calendar({ engine in
                let accounts = try engine.calendarAccounts()
                let agendas = accounts.isEmpty ? [] : try engine.keptEvents(from: CalendarDay(span.lowerBound), to: CalendarDay(span.upperBound))
                return (accounts, agendas)
            }) else { return }
            // Another day meanwhile: that one's reading goes on.
            guard span == wantedSpan else { return }
            calendar.accounts = kept.0
            calendar.isRead = true
            calendar.span = span
            for agenda in kept.1 {
                calendar.agendas[agenda.accountId] = agenda.over(calendar.agendas[agenda.accountId], from: span.lowerBound, to: span.upperBound)
            }
            arrangeCalendar()
        }
        await withTaskGroup(of: Void.self) { group in
            for account in calendar.accounts {
                let isFresh = calendar.readAt[account.id].map { clock.now().timeIntervalSince($0) < Self.freshFor } ?? false
                if again || isNew { group.addTask { await self.readCalendar(account.id) } }
                else if let reading = calendar.reads[account.id] { group.addTask { _ = await reading.value } }
                else if !isFresh { group.addTask { await self.readCalendar(account.id) } }
            }
        }
    }

    /// From the month before the day shown to the second after it. The one read already, while
    /// the day and its week are well inside it.
    private var wantedSpan: ClosedRange<Date> {
        let days = Calendar.days
        let week: TimeInterval = 7 * 24 * 60 * 60
        if let span = calendar.span, span.lowerBound.addingTimeInterval(week) <= calendar.day,
           calendar.day <= span.upperBound.addingTimeInterval(-2 * week) { return span }
        let month = days.dateInterval(of: .month, for: calendar.day)?.start ?? calendar.day
        let from = days.date(byAdding: .month, value: -1, to: month) ?? month
        let to = days.date(byAdding: DateComponents(month: 3, day: -1), to: month) ?? month
        return from...to
    }

    /// Reads an account at its provider, for the months around the day shown or for `others`.
    /// An answer that a later change or reading overtook is left out.
    @discardableResult
    func readCalendar(_ account: String, others: ClosedRange<Date>? = nil) async -> CalendarReading {
        guard let host, let span = others ?? calendar.span else { return .failed }
        let revision = nextRevision(account)
        let read = Task { () -> CalendarReading in
            let result: Result<CalendarAgenda, CalendarError>
            do throws(CalendarError) {
                result = .success(try await host.calendar {
                    try $0.refreshEvents(accountId: account, from: CalendarDay(span.lowerBound), to: CalendarDay(span.upperBound))
                })
            } catch {
                result = .failure(error)
            }
            guard self.calendar.revisions[account] == revision else { return .overtaken }
            self.calendar.reads[account] = nil
            switch result {
            case .success(let agenda):
                self.calendar.agendas[account] = agenda.over(self.calendar.agendas[account], from: span.lowerBound, to: span.upperBound)
                self.calendar.troubles[account] = nil
                if others == nil { self.calendar.readAt[account] = agenda.isWhole ? self.clock.now() : nil }
                self.arrangeCalendar()
                return .taken
            case .failure(let error):
                self.calendar.troubles[account] = error
                return .failed
            }
        }
        calendar.reads[account] = read
        return await read.value
    }

    /// What is on its way for the account is out of date from now on.
    @discardableResult
    func nextRevision(_ account: String) -> Int {
        calendar.reads[account] = nil
        calendar.revisions[account, default: 0] += 1
        return calendar.revisions[account] ?? 0
    }

    /// Whether every account was read for the months of these dates: only then is a time with
    /// nothing in it free.
    func knowsCalendar(_ from: Date, _ to: Date) -> Bool {
        calendar.accounts.allSatisfy { calendar.agendas[$0.id]?.knows(from, to) == true }
    }

    /// Reads the months of these dates where they are not known, in every account.
    func learnCalendar(_ from: Date, _ to: Date) async {
        if !calendar.isRead { await loadCalendar() }
        guard from <= to else { return }
        await withTaskGroup(of: Void.self) { group in
            for account in calendar.accounts { group.addTask { await self.learnCalendar(account.id, from, to) } }
        }
    }

    private func learnCalendar(_ account: String, _ from: Date, _ to: Date) async {
        for _ in 0..<4 {
            guard calendar.agendas[account]?.knows(from, to) != true else { return }
            // The one under way may bring them, and would be lost.
            if let reading = calendar.reads[account] {
                _ = await reading.value
            } else if case .overtaken = await readCalendar(account, others: from...to) {
                continue
            } else {
                return
            }
        }
    }

    /// Arranges what the page shows again: after a reading, a change, another Space.
    func arrangeCalendar() {
        let space = calendar.space
        let agendas = calendar.accounts.compactMap { calendar.agendas[$0.id] }
        calendar.book = CalendarBook(agendas, changes: calendar.changes) { info in
            guard let space, let own = self.space(ofCalendar: info.accountId) else { return true }
            return own == space
        }
    }

    /// Shows or hides a calendar here, whatever its provider does.
    func setCalendar(_ info: CalendarInfo, shown: Bool) async {
        guard let host, let index = calendar.agendas[info.accountId]?.calendars.firstIndex(where: { $0.id == info.id }) else { return }
        calendar.agendas[info.accountId]?.calendars[index].shown = shown
        // One being read has it as it was.
        nextRevision(info.accountId)
        arrangeCalendar()
        do throws(CalendarError) {
            try await host.calendar { try $0.setCalendarShown(accountId: info.accountId, calendarId: info.id, shown: shown) }
        } catch {
            show(Toast(icon: .alert, text: error.words, duration: Toast.telling))
        }
    }

    // MARK: Connecting

    /// The mail accounts whose calendar is not connected yet.
    var accountsWithoutCalendar: [Account] {
        accounts.filter { account in !calendar.accounts.contains { account.isAddress($0.email) } }
    }

    /// Signs in to a Google or Microsoft account's calendars on its own page. Nil when it is
    /// connected, or the page was closed; else why it is not.
    func connectCalendar(_ provider: OAuthProvider, email: String?, authenticate: WebAuthenticator) async -> CalendarError? {
        guard let host, !calendar.isConnecting else { return nil }
        guard let redirect = host.oauth.calendarRedirect(for: provider) else { return .NotSetUp }
        calendar.isConnecting = true
        defer { calendar.isConnecting = false }
        do throws(CalendarError) {
            let request = try await host.calendar {
                try $0.beginCalendarSignIn(service: provider == .google ? .google : .microsoft, redirectUri: redirect.uri, hint: email)
            }
            guard let url = URL(string: request.url) else { return .Failed(message: String(localized: "The sign-in page could not open. Try again.")) }
            let callback: URL?
            do {
                callback = try await authenticate(url, redirect.scheme)
            } catch {
                throw .Failed(message: String(localized: "The sign-in page could not open. Try again."))
            }
            guard let callback else {
                _ = try? await host.calendar { $0.cancelCalendarSignIn(requestId: request.id) }
                return nil
            }
            let account = try await host.calendar {
                try $0.finishCalendarSignIn(requestId: request.id, callbackUrl: callback.absoluteString)
            }
            await calendarConnected(account)
            return nil
        } catch {
            return error
        }
    }

    /// Connects iCloud's, Fastmail's or another server's calendars with a password.
    func connectCalDav(user: String, password: String, server: String) async -> CalendarError? {
        guard let host, !calendar.isConnecting else { return nil }
        calendar.isConnecting = true
        defer { calendar.isConnecting = false }
        do throws(CalendarError) {
            let account = try await host.calendar { try $0.addCaldavCalendar(user: user, password: password, server: server) }
            await calendarConnected(account)
            return nil
        } catch {
            return error
        }
    }

    private func calendarConnected(_ account: CalendarAccount) async {
        if let index = calendar.accounts.firstIndex(where: { $0.id == account.id }) {
            calendar.accounts[index] = account
        } else {
            calendar.accounts.append(account)
        }
        calendar.troubles[account.id] = nil
        if calendar.span == nil { calendar.span = wantedSpan }
        // Its calendars take a while: the page shows meanwhile.
        Task { await readCalendar(account.id) }
    }

    /// Forgets an account's calendars here. Changes of it still waiting go first.
    func disconnectCalendar(_ account: String) async {
        guard let host else { return }
        await sendCalendarChanges(of: account)
        do throws(CalendarError) {
            try await host.calendar { try $0.removeCalendarAccount(accountId: account) }
        } catch {
            show(Toast(icon: .alert, text: error.words, duration: Toast.telling))
            return
        }
        nextRevision(account)
        calendar.accounts.removeAll { $0.id == account }
        calendar.agendas[account] = nil
        calendar.troubles[account] = nil
        calendar.changed.remove(account)
        calendar.readAt[account] = nil
        arrangeCalendar()
    }

    // MARK: Invitations in emails

    /// Which address of the mail account an invitation was sent to: the one it invites, else the
    /// one its email is to. Nil when that is none, or could be several.
    func invited(by invite: CalendarInvite, in message: Message, of account: Account.ID) -> String? {
        guard let mail = self.account(account) else { return nil }
        let own = Set(mail.addresses.map { $0.lowercased() })
        let asked = own.intersection(invite.attendees.map { $0.lowercased() })
        if asked.count == 1 { return asked.first }
        let received = (asked.isEmpty ? own : asked).intersection((message.to + message.cc).map { $0.email.lowercased() })
        return received.count == 1 ? received.first : nil
    }

    /// The calendar accounts of the address an invitation was sent to: an answer from another
    /// would go out in another name.
    func calendars(for invite: CalendarInvite, in message: Message, of account: Account.ID) -> [CalendarAccount] {
        guard let address = invited(by: invite, in: message, of: account) else { return [] }
        return calendar.accounts.filter { $0.email.lowercased() == address }
    }

    /// The user's own copy of an invitation, from the same organizer, in the calendar it was sent
    /// to. Nil when it is in several that can answer.
    func event(for invite: CalendarInvite, in message: Message, of account: Account.ID) -> CalendarEvent? {
        guard !invite.uid.isEmpty, let organizer = invite.organizer?.lowercased() else { return nil }
        let own = calendars(for: invite, in: message, of: account).map(\.id)
        var copies = calendar.book.events.filter { event in
            event.uid == invite.uid && own.contains(event.accountId) && event.answer != nil
                && event.organizer?.email.lowercased() == organizer
                && (invite.recurrence == nil || invite.recurrence == (event.original ?? event.start).date)
        }
        let answerable = copies.filter(canAnswer)
        if !answerable.isEmpty { copies = answerable }
        guard Set(copies.map { [$0.accountId, $0.calendarId] }).count == 1 else { return nil }
        let now = clock.now()
        return copies.min { ($0.end.date <= now ? 1 : 0, $0.start.date) < ($1.end.date <= now ? 1 : 0, $1.start.date) }
    }

    /// The invitation in a file of an email; read from memory, no file is written for it. Quiet:
    /// nobody asked for it. Network the first time.
    func invitation(in file: Attachment, of thread: MailThread.ID) async -> CalendarInvite? {
        guard file.size.converted(to: .bytes).value <= Self.largestInvite else { return nil }
        let data = await engine(for: thread.account) {
            try $0.downloadAttachment(accountId: thread.account, messageId: file.messageID, attachmentId: file.attachmentID)
        }
        guard let data else { return nil }
        return (String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)).flatMap(CalendarInvite.parse)
    }

    /// No real invitation is larger, in bytes.
    private static let largestInvite: Double = 1_000_000

    /// Who to invite for what is typed: the people the user writes to, from the account of the
    /// calendar. Disk.
    func guests(for typed: String, besides guests: [EventGuest], from account: String?) async -> [Person] {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        let email = calendar.accounts.first { $0.id == account }?.email
        guard !typed.isEmpty, let mail = accounts.first(where: { mail in email.map(mail.isAddress) == true })?.id ?? defaultFrom else { return [] }
        let present = guests.map(\.email)
        let found = await engine(for: mail) { try $0.suggestContacts(accountId: mail, query: typed, present: present) } ?? []
        return found.prefix(4).map(Person.init)
    }

    /// Reads the calendars for an invitation that came after they were last read, or is
    /// further than the months read.
    func lookUp(_ invite: CalendarInvite, in message: Message, of account: Account.ID) async {
        await loadCalendar()
        guard event(for: invite, in: message, of: account) == nil, invite.end > clock.now() else { return }
        let months = invite.start...max(invite.start, invite.end)
        for own in calendars(for: invite, in: message, of: account) {
            let isShown = calendar.span.map { $0.contains(months.lowerBound) && $0.contains(months.upperBound) } ?? false
            if isShown {
                if let read = calendar.readAt[own.id], read > message.date { continue }
                await readCalendar(own.id)
            } else {
                // What is read around the day shown is not to be lost for it.
                if let reading = calendar.reads[own.id] { _ = await reading.value }
                await readCalendar(own.id, others: months)
            }
        }
    }
}

extension Account {
    /// Whether an address is the account's, or one of its aliases.
    func isAddress(_ address: String) -> Bool {
        ([email] + aliases.map(\.address)).contains { $0.caseInsensitiveCompare(address) == .orderedSame }
    }
}
