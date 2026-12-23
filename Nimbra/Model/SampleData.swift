import Foundation
import NimbraCore

/// The mail the previews, the tests and the demo launch (`-SignedIn YES`) show: the same
/// threads as the Figma frames and the desktop app's sample mode. `SampleEngine` serves
/// it as the engine would. Never shown to someone who signed in.
nonisolated enum SampleData {
    static let me = Person(name: "Luan Gjokaj", email: "luan@riangle.com", tone: .graphite)
    static let mira = Person(name: "Mira Kovač", email: "mira@northwind.studio", tone: .violet)
    static let jonah = Person(name: "Jonah Reyes", email: "jonah@northwind.studio", tone: .mint)
    static let ana = Person(name: "Ana Petrović", email: "ana@northwind.studio", tone: .amber)
    static let stripe = Person(name: "Stripe", email: "payouts@stripe.com", tone: .graphite)
    static let linear = Person(name: "Linear", email: "notifications@linear.app", tone: .sky)
    static let elena = Person(name: "Elena Brooks", email: "elena@northwind.studio", tone: .rose)
    static let noor = Person(name: "Noor Haddad", email: "noor@northwind.studio", tone: .sky)
    // MARK: Compose
    /// People the address suggestions offer (13 · Compose · Suggestions).
    static let joana = Person(name: "Joana Silva", email: "joana@riangle.com", tone: .rose)
    static let jordan = Person(name: "Jordan Pike", email: "jordan@pike.dev", tone: .sky)

    /// A Gmail account (with the split inbox) and one with its own servers.
    static let work = Account(
        id: "sample-work", email: "luan@riangle.com", kind: .gmail, isDefault: true, aliases: gmailAliases,
        replyTo: "hello@riangle.com", gmailSignature: true
    )
    /// The work account's verified "Send mail as" addresses in Gmail: one Gmail sends,
    /// one on another domain it sends too (so it may be treated as spam), and one it sends
    /// through that domain's own server.
    static let gmailAliases: [Account.Alias] = {
        var gjokaj = Account.Alias(address: "luan@gjokaj.dev", name: "Luan Gjokaj", fromGmail: true)
        gjokaj.replyTo = "desk@gjokaj.dev"
        gjokaj.gmailSignature = true
        gjokaj.unaligned = true
        var studio = Account.Alias(address: "studio@gjokaj.dev", name: "Gjokaj Studio", fromGmail: true)
        studio.relay = "smtp.gjokaj.dev"
        return [Account.Alias(address: "info@riangle.com", name: "Luan Gjokaj", fromGmail: true), gjokaj, studio]
    }()
    static let personal = Account(
        id: "sample-personal", email: "luan@example.com", kind: .imap,
        aliases: [Account.Alias(address: "hello@example.com", name: "Luan Gjokaj")],
        nickname: "Personal", color: "#16a766"
    )
    static let accounts = [work, personal]
    /// A third account with no mail, for the demo launch's Spaces (`-SampleSpaces YES`):
    /// the Side project Space's.
    static let press = Account(id: "sample-press", email: "press@riangle.com", kind: .imap, nickname: "Press")
    /// The accounts of the demo launch with Spaces (`SampleEngine.makeSampleSpaces`).
    static let spaced = [work, personal, press]

    /// A sample thread, and where it sits: its account's Gmail category (none for an
    /// account with its own servers).
    struct Item: Sendable {
        var thread: MailThread
        var category: SplitCategory?
    }

    /// Times are today's (9:41 and earlier) or this week's, from `now`.
    static func mail(now: Date = .now, calendar: Calendar = .current) -> [Item] {
        let day = calendar.startOfDay(for: now)
        func today(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func daysAgo(_ days: Int, _ hour: Int = 10) -> Date {
            let d = calendar.date(byAdding: .day, value: -days, to: day) ?? day
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d) ?? d
        }
        func id(_ account: Account, _ thread: String) -> MailThread.ID {
            MailThread.ID(account: account.id, thread: thread)
        }
        func sealed(_ message: Message, _ security: MessageSecurity) -> Message {
            var message = message
            message.security = security
            return message
        }
        return [
            Item(thread: MailThread(
                id: id(work, "launch"),
                subject: "Q4 launch plan, final review",
                messages: [
                    Message(from: mira, to: [me, jonah], date: daysAgo(2), body: "First pass of the deck. Timeline still says Nov 28, fixing now."),
                    // Unread with the latest: the conversation opens on both (Folding.opening).
                    Message(from: jonah, to: [mira, me], date: daysAgo(1), body: "Numbers look right to me. Looping Luan in for final sign-off.", unread: true),
                    // Signed with a trusted certificate (`SampleSecurity`).
                    sealed(Message(
                        from: mira, to: [me, jonah], cc: [ana],
                        replyTo: Person(name: "", email: "launch@northwind.studio"), date: today(9, 41),
                        body: "Hi Luan,\n\nFinal deck is attached with the updated timeline. We pushed the public launch to December 9, so the new onboarding flow gets one more round of testing.\n\nTwo things before Friday: the pricing tiers on slide 14, and a date for the press embargo.",
                        attachments: [Attachment(name: "Q4-Launch-Plan.pdf", kind: "PDF", size: .init(value: 4.2, unit: .megabytes))],
                        unread: true
                    ), SampleSecurity.miras),
                ],
                labels: ["Needs reply", "Product", "Due Fri"], isUnread: true
            ), category: .primary),
            Item(thread: MailThread(
                id: id(work, "payout"),
                subject: "November payout",
                messages: [Message(
                    from: stripe, to: [me], date: today(9, 12), body: "€24,180.00 arrives Nov 22 in your account ending 4421.",
                    html: payoutHTML, unsubscribe: "https://example.com/unsubscribe"
                )],
                isUnread: true
            ), category: .updates),
            Item(thread: MailThread(
                id: id(work, "audit"),
                subject: "Component audit",
                messages: [
                    // With her OpenPGP key: Add key under it.
                    Message(
                        from: elena, to: [jonah], date: daysAgo(1), body: "Can you look at the menus before the review?",
                        attachments: [Attachment(
                            name: "OpenPGP_0xC49F06A15DE7B813.asc", kind: "ASC", size: .init(value: 3180, unit: .bytes), mime: "application/pgp-keys"
                        )]
                    ),
                    // Encrypted, and signed by a key nobody compared.
                    sealed(
                        Message(from: jonah, to: [me], date: today(8, 47), body: "Two edge cases with focus rings in dark mode, and the menu spacing."),
                        SampleSecurity.jonahs
                    ),
                ],
                isUnread: true
            ), category: .primary),
            Item(thread: MailThread(
                id: id(work, "offsite"),
                subject: "Lisbon offsite",
                messages: [Message(
                    from: ana, to: [me], date: today(7, 38), body: "Flights booked. Everyone lands Thursday afternoon, dinner at eight.",
                    attachments: [
                        Attachment(name: "Lisbon-Itinerary.pdf", kind: "PDF", size: .init(value: 320, unit: .kilobytes)),
                        // A calendar invitation: Add to Calendar (`CalendarInvite`).
                        Attachment(name: "Offsite-dinner.ics", kind: "ICS", size: .init(value: 1, unit: .kilobytes), mime: "text/calendar"),
                    ],
                    // The reader's text with a remote image (Settings › Show images in reader mode).
                    blocks: [
                        TextBlock(kind: .paragraph, quoteDepth: 0, text: "Flights booked. Everyone lands Thursday afternoon, dinner at eight.", spans: []),
                        TextBlock(kind: .image(src: "https://images.example.com/lisbon-dinner.jpg", alt: "The restaurant in Alfama"), quoteDepth: 0, text: "", spans: []),
                    ]
                )],
                labels: ["Travel"], isStarred: true
            ), category: .primary),
            // A long conversation: its middle folds into one line (Folding.hidden).
            Item(thread: MailThread(
                id: id(work, "website"),
                subject: "Website copy, round two",
                messages: [
                    Message(from: mira, to: [me, jonah], date: daysAgo(4), body: "Pasted the new hero line and the three feature blurbs into the doc."),
                    Message(from: jonah, to: [mira, me], date: daysAgo(4, 15), body: "The second blurb runs long on mobile. Can we cut it to one sentence?"),
                    Message(from: noor, to: [mira, jonah, me], date: daysAgo(3), body: "Legal is fine with everything except the word \"unlimited\" on pricing."),
                    Message(from: mira, to: [jonah, noor, me], date: daysAgo(3, 16), body: "Swapped it for \"generous\". Jonah, shorter blurb is in."),
                    Message(from: me, to: [mira, jonah, noor], date: daysAgo(2), body: "Reads well. One more pass on the download page and we ship it.", ownCopy: true),
                    Message(from: jonah, to: [mira, noor, me], date: daysAgo(1), body: "Download page is updated, screenshots too."),
                    Message(from: mira, to: [jonah, noor, me], date: daysAgo(1, 17), body: "Merged. It goes live with Thursday's deploy, thanks all."),
                ],
                labels: ["Product"]
            ), category: .primary),
            Item(thread: MailThread(
                id: id(work, "issues"),
                subject: "3 issues assigned",
                messages: [Message(from: linear, to: [me], date: today(7, 2), body: "NIM-214 Command palette fuzzy matching, and two more for this cycle.")]
            ), category: .updates),
            Item(thread: MailThread(
                id: id(personal, "moodboard"),
                subject: "Nimbra moodboard",
                messages: [Message(from: elena, to: [me], date: daysAgo(3), body: "Pulled a few more references for the aurora, see the board.")]
            ), category: nil),
        ]
    }

    // MARK: Reading

    /// The payout notice as HTML (a light, table-laid email with a remote picture and a
    /// link): what the Thread screen shows in the mail view.
    static let payoutHTML = """
    <html><body style="background:#f6f9fc;margin:0">
    <table width="600" cellpadding="0" cellspacing="0" style="margin:0 auto;background:#ffffff;border:1px solid #e3e8ee;border-radius:8px">
    <tr><td style="padding:32px 40px 8px"><img src="https://images.example.com/payout.png" width="520" height="120" alt="Payout"></td></tr>
    <tr><td style="padding:16px 40px;font:16px/24px -apple-system,Helvetica,Arial,sans-serif;color:#414552">
    <h1 style="font-size:24px;color:#1a1b25;margin:0 0 12px">Your payout is on its way</h1>
    <p>€24,180.00 arrives <b>Nov 22</b> in your account ending 4421.</p>
    <p><a href="https://example.com/payouts/po_1" style="display:inline-block;background:#635bff;color:#ffffff;padding:10px 18px;border-radius:6px;text-decoration:none">View payout</a></p>
    <p style="color:#8792a2;font-size:13px">You get this because payout notices are on for your account.</p>
    </td></tr></table></body></html>
    """

    /// The sample threads alone.
    static func threads(now: Date = .now) -> [MailThread] {
        mail(now: now).map(\.thread)
    }
}
