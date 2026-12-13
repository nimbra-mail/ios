import Foundation
import NimbraCore

/// The sample mail outside the inboxes, as the 06 · Mailboxes and 11 · mailbox frames show
/// it: drafts, sent mail with reminders on it, a label's threads, Done, and blocked
/// senders.
nonisolated extension SampleData {
    /// A sample thread kept in one mailbox other than the inbox.
    struct Filed: Sendable {
        var thread: MailThread
        var mailbox: Mailbox
    }

    static let tap = Person(name: "TAP Air Portugal", email: "booking@flytap.com", tone: .sky)
    static let airbnb = Person(name: "Airbnb", email: "automated@airbnb.com", tone: .rose)
    static let prize = Person(name: "Rewards Desk", email: "rewards@prize-desk.example", tone: .amber)

    /// Each account's labels, in Gmail's order (by name) as 15 · Labels lists them.
    static let labels: [Account.ID: [String]] = [
        work.id: ["Product", "Needs reply", "Due Fri", "Design", "Finance", "Finance/Investing", "Finance/Investing/Bonds", "Finance/Taxes", "Travel"],
        personal.id: ["Travel"],
    ]

    /// The colours the sample labels have, by account then label name (as Gmail keeps them).
    static let labelColors: [Account.ID: [String: String]] = [
        work.id: ["Product": "#4a86e8", "Needs reply": "#fb4c2f", "Finance": "#16a766", "Travel": "#ffad47"],
    ]

    /// Unread conversations in each account's own folders and labels, outside the inbox
    /// (`countUnreadElsewhere`, for the badge of all folders).
    static let unreadElsewhere: [Account.ID: UInt32] = [work.id: 3, personal.id: 1]

    /// Each account's blocked senders (12 · Blocked senders).
    static let blocked: [Account.ID: [String]] = [
        work.id: ["hello@dealsdaily.co", "news@growthweekly.io"],
        personal.id: ["kai@brenner.io"],
    ]

    static func filed(now: Date = .now, calendar: Calendar = .current) -> [Filed] {
        let day = calendar.startOfDay(for: now)
        func at(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let d = calendar.date(byAdding: .day, value: -days, to: day) ?? day
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: d) ?? d
        }
        func thread(_ account: Account, _ id: String, _ subject: String, _ who: Person?, _ snippet: String, _ date: Date, labels: [String] = []) -> MailThread {
            MailThread(
                id: MailThread.ID(account: account.id, thread: id), subject: subject, sender: who,
                snippet: snippet, date: date, messageCount: 1, labels: labels
            )
        }
        // In Sent and Drafts the row names who it is to, as the engine's rows do.
        return [
            Filed(thread: thread(work, "draft-launch", "Re: Q4 launch plan", mira,
                                 "Looks great, signing off now. One note on slide 14: let’s keep the annual discount at 20%. On Thu, 26 Nov 2026 at 09:41, Mira Kovač <mira@northwind.studio> wrote: > Final deck is attached with the updated timeline.", at(0, 9, 52)), mailbox: .drafts),
            Filed(thread: thread(work, "draft-audit", "Re: Component audit", jonah,
                                 "Both fixed. The focus ring now follows the accent in dark mode.", at(1, 17, 20)), mailbox: .drafts),
            Filed(thread: thread(work, "draft-holiday", "Holiday plans", nil,
                                 "Thinking about the last week of December, somewhere warm.", at(2, 21, 5)), mailbox: .drafts),
            Filed(thread: thread(work, "sent-launch", "Q4 launch plan", mira,
                                 "You: Signing off now. One note on slide 14 about the annual discount.", at(0, 9, 58)), mailbox: .sent),
            Filed(thread: thread(work, "sent-audit", "Component audit", jonah,
                                 "You: Sending the two dark mode fixes tomorrow morning.", at(0, 8, 55)), mailbox: .sent),
            Filed(thread: thread(work, "sent-offsite", "Lisbon offsite", ana,
                                 "You: Can you book the dinner for eight? I will send the list.", at(1, 18, 10), labels: ["Travel"]), mailbox: .sent),
            Filed(thread: thread(work, "kickoff", "Kickoff notes", elena,
                                 "Notes from Monday are in the doc. Owners next to every item.", at(5, 11)), mailbox: .done),
            Filed(thread: thread(personal, "tap", "Your booking TP1351", tap,
                                 "Lisbon, December 3. Check-in opens 36 hours before you fly.", at(3, 10)), mailbox: .done)
                .labelled("Travel"),
            Filed(thread: thread(personal, "airbnb", "Reservation confirmed", airbnb,
                                 "Alfama loft, December 3 to 6. Your host is Inês.", at(8, 10)), mailbox: .done)
                .labelled("Travel"),
            // Search's Trash and Spam switch finds these.
            Filed(thread: thread(work, "trash-launch", "Q4 launch plan, first draft", mira,
                                 "The first pass at the deck. Superseded by the final one.", at(9, 15)), mailbox: .trash),
            Filed(thread: thread(work, "spam-prize", "Your Q4 launch reward is waiting", prize,
                                 "Claim your reward before Friday. Click the link to confirm your details.", at(2, 4, 12)), mailbox: .spam),
        ]
    }

    /// The reminders on sent mail (11 · Reminders): back if nobody replies by then.
    static func reminders(now: Date = .now, calendar: Calendar = .current) -> [SnoozedThread] {
        let morning = { (days: Int) -> Int64 in
            let d = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) ?? now
            return (calendar.date(bySettingHour: 8, minute: 0, second: 0, of: d) ?? d).milliseconds
        }
        return filed(now: now, calendar: calendar)
            .filter { $0.mailbox == .sent }
            .enumerated()
            .map { index, filed in
                let thread = filed.thread
                return SnoozedThread(
                    threadId: thread.id.thread, accountId: thread.id.account, untilMs: morning(index < 2 ? 1 : 5),
                    onlyIfNoReply: true, subject: thread.subject, sender: thread.sender?.name ?? "", snippet: thread.snippet
                )
            }
    }
}

nonisolated extension SampleData.Filed {
    func labelled(_ name: String) -> Self {
        var filed = self
        filed.thread.labels.append(name)
        return filed
    }
}

nonisolated extension SampleData {
    /// The demo's drafts as Drafts opens them: the reply to Mira as Gmail's web app saves
    /// one (its own wrapper, then the quote with its "On … wrote:" line), the others plain.
    static func draft(_ threadId: String) -> DraftMessage? {
        switch threadId {
        case "draft-launch":
            let quoted = "On Thu, 26 Nov 2026 at 09:41, Mira Kovač <\(mira.email)> wrote:\n> Final deck is attached with the updated timeline."
            let quote = "<div class=\"gmail_quote gmail_quote_container\"><div dir=\"ltr\" class=\"gmail_attr\">On Thu, 26 Nov 2026 at 09:41, Mira Kovač &lt;\(mira.email)&gt; wrote:<br></div><blockquote class=\"gmail_quote\"><div>Final deck is attached with the <b>updated timeline</b>.</div></blockquote></div>"
            let written = "Looks great, signing off now. One note on slide 14: let’s keep the annual discount at 20%."
            return DraftMessage(
                id: threadId, threadId: threadId, to: mira.email, cc: "", bcc: "", subject: "Re: Q4 launch plan", body: written + "\n\n" + quoted,
                quoted: quoted, html: "<div dir=\"ltr\"><div>\(written)</div></div><br>" + quote, attachments: [], reply: nil, from: nil
            )
        case "draft-audit":
            let written = "Both fixed. The focus ring now follows the accent in dark mode."
            return DraftMessage(
                id: threadId, threadId: threadId, to: jonah.email, cc: "", bcc: "", subject: "Re: Component audit", body: written,
                quoted: nil, html: "<div dir=\"ltr\"><div>\(written)</div></div>", attachments: [], reply: nil, from: nil
            )
        case "draft-holiday":
            let written = "Thinking about the last week of December, somewhere warm."
            return DraftMessage(
                id: threadId, threadId: threadId, to: "", cc: "", bcc: "", subject: "Holiday plans", body: written,
                quoted: nil, html: "<div dir=\"ltr\"><div>\(written)</div></div>", attachments: [], reply: nil, from: nil
            )
        default:
            return nil
        }
    }
}
