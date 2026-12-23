import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What the Mac app fixed in 0.1.31 to 0.1.35, on iOS: every folder counted, Spam's unread
/// counted, every message's time, and iCloud+ custom domains asked for their iCloud address.
@MainActor
struct MacParityTests {
    // MARK: Counts

    @Test func everyFolderIsCounted() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let folders = (1...12).map { NimbraCore.Label(id: "F\($0)", name: "Folder \($0)") }
        engine.state.withLock { $0.labels["i1"] = folders }
        let app = Fixture.app(engine)
        await app.start()
        let inbox = ListingKey(account: "i1", mailbox: .inbox)
        await app.refresh(inbox)
        await app.refresh(inbox)
        let asked = engine.state.withLock { $0.countsAsked }
        #expect(asked.contains("INBOX"))
        #expect(folders.allSatisfy { asked.contains($0.id) })
    }

    @Test func spamShowsItsUnreadCount() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.counts["i1"] = [LabelCount(labelId: "SPAM", unread: 3, total: 5)] }
        let app = Fixture.app(engine)
        await app.start()
        await app.refresh(ListingKey(account: "i1", mailbox: .inbox))
        #expect(engine.state.withLock { $0.countsAsked }.contains("SPAM"))
        #expect(app.count(.spam, in: "i1") == 3)
        #expect(app.everyCount(.spam) == 3)
        #expect(Mailbox.trash.countedLabels.isEmpty && Mailbox.sent.countedLabels.isEmpty)
    }

    // MARK: Times

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 4))!
    }

    @Test func aMessageShowsItsTimeAndItsDayUnlessToday() {
        let now = at(2026, 12, 5, 18)
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        let today = MailDate.sent(at(2026, 12, 5), now: now, calendar: calendar)
        #expect(today == at(2026, 12, 5).formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone)))

        let yesterday = MailDate.sent(at(2026, 12, 4), now: now, calendar: calendar)
        #expect(yesterday == at(2026, 12, 4).formatted(style.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
        #expect(yesterday != MailDate.sent(at(2026, 12, 4, 15), now: now, calendar: calendar))

        let lastYear = MailDate.sent(at(2025, 12, 4), now: now, calendar: calendar)
        #expect(lastYear.contains("2025"))
    }

    @Test func aRowShowsTheYearOfOlderMail() {
        let now = at(2026, 12, 5, 18)
        #expect(MailDate.short(at(2026, 12, 4), now: now, calendar: calendar) == String(localized: "Yesterday"))
        #expect(!MailDate.short(at(2026, 3, 4), now: now, calendar: calendar).contains("2026"))
        #expect(MailDate.short(at(2025, 3, 4), now: now, calendar: calendar).contains("2025"))
    }

    // MARK: iCloud+ custom domains

    @Test(arguments: [
        ("you@example.com", "you@example.com", true),
        ("you@example.com", "You@Example.COM", true),
        ("you@example.com", "you", true),
        // Another name typed already: the password is what is wrong.
        ("you@example.com", "you@icloud.com", false),
        ("you@example.com", "johnappleseed", false),
        // An iCloud address of its own.
        ("you@icloud.com", "you@icloud.com", false),
        ("you@ME.com", "you", false),
    ])
    func iCloudWantsItsAddressForACustomDomain(email: String, username: String, asks: Bool) {
        let refused = MailError.needsAppPassword(accountID: nil, provider: .apple)
        #expect(ImapSetup.iCloudWantsItsAddress(refused, email: email, username: username) == asks)
        let yahoo = MailError.needsAppPassword(accountID: nil, provider: .yahoo)
        #expect(!ImapSetup.iCloudWantsItsAddress(yahoo, email: email, username: username))
    }

    @Test func aCustomDomainIsAskedForItsICloudAddress() async {
        let engine = FakeEngine()
        let servers = MailServers(
            username: "ana@example.org",
            imap: MailServer(host: "imap.mail.me.com", port: 993, security: .tls),
            smtp: MailServer(host: "smtp.mail.me.com", port: 587, security: .startTls)
        )
        engine.state.withLock { $0.discovery = .servers(servers: servers) }
        engine.fail("addImapAccount", with: .NeedsAppPassword(accountId: nil, provider: .apple))
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@example.org"
        setup.password = "app-specific"
        await setup.submit(with: app)

        #expect(setup.step == .servers)
        #expect(setup.asksICloudAddress)
        #expect(setup.username.isEmpty)
        #expect(setup.incoming.host == "imap.mail.me.com")
        guard case .refused(let refusal) = setup.notice else { Issue.record("not refused"); return }
        #expect(refusal.message == ImapSetup.iCloudCustomDomain)

        setup.username = "ana@icloud.com"
        await setup.submit(with: app)
        #expect(setup.isDone)
        #expect(engine.calls.contains("addImap ana@example.org imap.mail.me.com:993 smtp.mail.me.com:587 ana@icloud.com"))
    }
}
