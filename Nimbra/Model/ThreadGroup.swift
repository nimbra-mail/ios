import Foundation

/// Threads under an overline in a mailbox's list: by how long ago they came, as the Mac
/// groups them (TODAY, YESTERDAY, THIS WEEK, LAST WEEK, then NOVEMBER and 2025), and by
/// when they come back (TOMORROW, NEXT WEEK…) in Snoozed and Reminders.
nonisolated struct ThreadGroup: Identifiable, Sendable {
    /// How a list groups its threads.
    enum Kind: Sendable {
        /// By how long ago each came: today, yesterday, this week, last week, a month of
        /// this year, an earlier year.
        case past
        /// By when each comes back: today, tomorrow, this week, next week, later.
        case upcoming
    }

    let title: String
    var threads: [MailThread]

    var id: String { title }

    /// The threads in order, under their overlines; `date` is when each is placed (its
    /// date, or when it comes back).
    static func group(
        _ threads: [MailThread], as kind: Kind, date: (MailThread) -> Date,
        now: Date = .now, calendar: Calendar = .current
    ) -> [ThreadGroup] {
        var groups: [ThreadGroup] = []
        for thread in threads {
            let title = Self.title(of: date(thread), as: kind, now: now, calendar: calendar)
            if let index = groups.firstIndex(where: { $0.id == title }) {
                groups[index].threads.append(thread)
            } else {
                groups.append(ThreadGroup(title: title, threads: [thread]))
            }
        }
        return groups
    }

    /// The Inbox's threads as it lists them: with Starred first on (Settings › Lists and swipes)
    /// and a thread starred, the starred ones above the rest without groups, as the Mac
    /// does; otherwise the groups alone.
    static func inbox(
        _ threads: [MailThread], starredFirst: Bool, now: Date = .now, calendar: Calendar = .current
    ) -> InboxLayout {
        let date = { (thread: MailThread) in thread.date }
        guard starredFirst, threads.contains(where: \.isStarred) else {
            return InboxLayout(starred: nil, groups: group(threads, as: .past, date: date, now: now, calendar: calendar))
        }
        return InboxLayout(
            starred: threads.filter(\.isStarred),
            groups: group(threads.filter { !$0.isStarred }, as: .past, date: date, now: now, calendar: calendar)
        )
    }

    private static func title(of date: Date, as kind: Kind, now: Date, calendar: Calendar) -> String {
        switch kind {
        case .past: past(date, now: now, calendar: calendar)
        case .upcoming: upcoming(date, now: now, calendar: calendar)
        }
    }

    private static func past(_ date: Date, now: Date, calendar: Calendar) -> String {
        // Or ahead: a sender's clock running fast.
        if date >= calendar.startOfDay(for: now) { return String(localized: "TODAY") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return String(localized: "YESTERDAY") }
        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) { return String(localized: "THIS WEEK") }
        if let last = calendar.date(byAdding: .weekOfYear, value: -1, to: now),
           calendar.isDate(date, equalTo: last, toGranularity: .weekOfYear) { return String(localized: "LAST WEEK") }
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(isThisYear ? style.month(.wide) : style.year()).uppercased(with: .current)
    }

    private static func upcoming(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "TODAY") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return String(localized: "TOMORROW") }
        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) { return String(localized: "THIS WEEK") }
        if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: now),
           calendar.isDate(date, equalTo: next, toGranularity: .weekOfYear) { return String(localized: "NEXT WEEK") }
        return String(localized: "LATER")
    }
}

/// How the Inbox lists its threads (`ThreadGroup.inbox`).
nonisolated struct InboxLayout: Sendable {
    /// Starred first: the starred threads under STARRED, in the list's order; the groups
    /// are then the rest, under EVERYTHING ELSE. Nil: no sections, the groups are all.
    var starred: [MailThread]?
    var groups: [ThreadGroup]
    /// Starred senders: the section stands on its own ground, and lists the newest only.
    var isStarredMarked = false
    /// The section has more than it lists: Show all under it.
    var hasMoreStarred = false
}
