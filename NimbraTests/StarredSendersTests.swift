import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Starred senders: Star sender and Stop starring sender with their Undo, and the Starred
/// section that, with Collapse starred emails on, lists the newest three.
@MainActor
struct StarredSendersTests {
    private static let id = Nimbra.MailThread.ID(account: "g1", thread: "t1")
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)

    private func thread(
        _ thread: String = "t1", from email: String = "Mira@Example.com", starred: Bool = false, date: Date = .now
    ) -> Nimbra.MailThread {
        Nimbra.MailThread(
            id: .init(account: "g1", thread: thread), subject: thread, sender: Person(name: "Mira", email: email),
            snippet: "", date: date, messageCount: 1, isStarred: starred
        )
    }

    private func app(
        _ engine: FakeEngine = FakeEngine(), on: Bool = true, collapse: Bool? = nil, threads: [Nimbra.MailThread]? = nil
    ) async -> AppModel {
        engine.state.withLock { state in
            if state.accounts.isEmpty { state.accounts = [Fixture.gmail] }
            state.preferences.starredSendersOn = on
            // The section cut to its newest, which most of these tests are about.
            state.preferences.collapseStarred = collapse ?? on
        }
        let app = Fixture.app(engine)
        await app.reloadAccounts()
        await app.loadPreferences()
        app.listings = [Self.inbox: Listing(threads: threads ?? [thread()])]
        return app
    }

    private func undo(_ app: AppModel) async throws {
        let action = try #require(app.toast?.action)
        await app.run(action)
    }

    private func isStarred(_ app: AppModel) -> Bool? { app.thread(Self.id)?.isStarred }

    // MARK: Actions

    @Test func starringASenderListsThemAndStarsTheThread() async {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        #expect(app.starredSenders.map(\.address) == ["mira@example.com"])
        #expect(app.isStarredSender("mira@example.com"))
        #expect(isStarred(app) == true)
        #expect(app.toast?.text == "mira@example.com added to starred senders")
        #expect(engine.calls.contains("apply t1 star"))
    }

    @Test func undoTakesTheSenderAndTheStarBack() async throws {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        try await undo(app)
        #expect(app.starredSenders.isEmpty)
        #expect(isStarred(app) == false)
        #expect(engine.calls.contains("apply t1 unstar"))
    }

    @Test func undoLeavesAStarThatWasThereBefore() async throws {
        let engine = FakeEngine()
        let app = await app(engine, threads: [thread(starred: true)])
        await app.toggleStarSender(of: Self.id)
        try await undo(app)
        #expect(app.starredSenders.isEmpty)
        #expect(isStarred(app) == true)
        #expect(!engine.calls.contains { $0.hasPrefix("apply") })
    }

    @Test func stopStarringLeavesTheStarAndUndoPutsThemBack() async throws {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        let added = app.starredSenders
        await app.toggleStarSender(of: Self.id)
        #expect(app.starredSenders.isEmpty)
        #expect(isStarred(app) == true)
        #expect(app.toast?.text == "mira@example.com removed from starred senders")
        try await undo(app)
        #expect(app.starredSenders == added)
    }

    @Test func aRefusedStarKeepsTheSenderAndSaysWhy() async throws {
        let engine = FakeEngine()
        let app = await app(engine)
        engine.fail("apply", with: .Failed(message: "No."))
        await app.toggleStarSender(of: Self.id)
        #expect(app.starredSenders.count == 1)
        #expect(isStarred(app) == false)
        #expect(app.alert != nil)
        try await undo(app)
        #expect(app.starredSenders.isEmpty)
        #expect(!engine.calls.contains("apply t1 unstar"))
    }

    @Test func offlineTheStarWaitsAndTheSenderIsListed() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.outcome = .queued }
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        #expect(app.starredSenders.count == 1)
        #expect(isStarred(app) == true)
    }

    @Test func aRefusedListChangeStarsNothing() async {
        let engine = FakeEngine()
        let app = await app(engine)
        engine.fail("starSender", with: .Failed(message: "No."))
        await app.toggleStarSender(of: Self.id)
        #expect(app.starredSenders.isEmpty)
        #expect(isStarred(app) == false)
        #expect(app.toast == nil)
        #expect(app.alert != nil)
    }

    @Test func aFullListSaysSoAndStarsNothing() async {
        let engine = FakeEngine()
        engine.state.withLock { state in
            state.starredSenders = (0..<500).map { StarredSenderEntry(address: "\($0)@example.com", sinceMs: 0) }
        }
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        #expect(app.toast?.text == "You can have at most 500 starred senders")
        #expect(isStarred(app) == false)
    }

    @Test func notOfferedWhenOffOrForYourOwnOrNoAddress() async {
        let off = await app(on: false)
        #expect(off.starrableSender(of: Self.id) == nil)
        let own = await app(threads: [thread(from: "ANA@gmail.com")])
        #expect(own.starrableSender(of: Self.id) == nil)
        let none = await app(threads: [thread(from: "")])
        #expect(none.starrableSender(of: Self.id) == nil)
    }

    @Test(arguments: [
        "mira@пошта.example", "mi\u{202E}ra@example.com", "mi\u{200B}ra@example.com",
        "mira@example", "a@b@example.com", "mira <x>@example.com",
        String(repeating: "a", count: 250) + "@example.com",
    ])
    func notOfferedForWhatTheEngineCallsNoAddress(_ address: String) async {
        let app = await app(threads: [thread(from: address)])
        #expect(app.starrableSenders(of: Self.id).isEmpty)
    }

    @Test func theFakeRefusesNoAddressAsTheEngineDoes() {
        let engine = FakeEngine()
        #expect(throws: NimbraError.self) { try engine.starSender(address: "mi\u{202E}ra@example.com") }
        #expect(engine.starredSenders().isEmpty)
    }

    @Test func aLongAddressIsCutAsTheMacCutsIt() {
        #expect(AppModel.shownAddress("mira@example.com") == "mira@example.com")
        #expect(
            AppModel.shownAddress("a.very.long.name.indeed.of.someone@example.com")
                == "a.very.long.name.in…@example.com")
        let domain = "a@a-domain-that-is-much-too-long-by-itself.example"
        #expect(AppModel.shownAddress(domain) == String(domain.prefix(31)) + "…")
    }

    @Test func theNoticeCutsALongAddress() async {
        let app = await app(threads: [thread(from: "a.very.long.name.indeed.of.someone@example.com")])
        await app.toggleStarSender(of: Self.id)
        #expect(app.toast?.text == "a.very.long.name.in…@example.com added to starred senders")
        #expect(app.starredSenders.map(\.address) == ["a.very.long.name.indeed.of.someone@example.com"])
    }

    @Test func notOfferedForMailWaitingAtTheGatekeeper() async {
        let app = await app()
        app.waitingMail = [thread()]
        #expect(app.starrableSender(of: Self.id) == nil)
    }

    @Test func yourOwnReplyOffersTheOtherPerson() async {
        var replied = thread(from: "ana@gmail.com")
        replied.senders = [Person(name: "Ana", email: "ana@gmail.com"), Person(name: "Mira", email: "mira@example.com")]
        let app = await app(threads: [replied])
        #expect(app.starrableSender(of: Self.id)?.email == "mira@example.com")
    }

    private func crowd() -> Nimbra.MailThread {
        var crowd = thread(from: "ana@gmail.com")
        crowd.senders = ["mira", "ana", "Mira", "bo", "cy", "di"].map {
            Person(name: $0.capitalized, email: $0 == "ana" ? "ana@gmail.com" : "\($0)@example.com")
        }
        return crowd
    }

    @Test func eachOfTheThreeLatestSendersIsOffered() async {
        let app = await app(threads: [crowd()])
        #expect(app.starrableSenders(of: Self.id).map(\.name) == ["Mira", "Bo", "Cy"])
    }

    @Test func starringOneOfSeveralListsThatOne() async {
        let app = await app(threads: [crowd()])
        await app.toggleStarSender(of: Self.id, from: Person(name: "Bo", email: "bo@example.com"))
        #expect(app.starredSenders.map(\.address) == ["bo@example.com"])
        #expect(app.toast?.text == "bo@example.com added to starred senders")
        #expect(app.isStarredSender("BO@example.com"))
        #expect(!app.isStarredSender("mira@example.com"))
    }

    @Test func aGroupOffersItsOwnSender() async {
        let app = await app(threads: [crowd()])
        #expect(app.starrableSender(of: Self.id, group: "bo@example.com")?.name == "Bo")
        #expect(app.starrableSender(of: Self.id, group: "ana@gmail.com") == nil)
    }

    @Test func blockingReadsTheListAgain() async {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        // The engine takes a blocked sender off the list.
        engine.state.withLock { $0.starredSenders = [] }
        await app.blockSender(of: Self.id)
        #expect(app.starredSenders.isEmpty)
    }

    @Test func aBlockThatFailsHalfwayReadsTheListAgain() async {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        // Off the list already, then the move to Blocked is refused.
        engine.state.withLock { $0.starredSenders = [] }
        engine.fail("blockSender", with: .Failed(message: "No."))
        await app.blockSender(of: Self.id)
        #expect(app.starredSenders.isEmpty)
    }

    @Test func removingInSettingsCanBeUndoneThere() async throws {
        let engine = FakeEngine()
        let app = await app(engine)
        await app.toggleStarSender(of: Self.id)
        app.showsSettings = true
        await app.removeStarredSender("mira@example.com")
        #expect(app.starredSenders.isEmpty)
        #expect(app.settingsToast?.text == "mira@example.com removed from starred senders")
        try await undo(app)
        #expect(app.starredSenders.map(\.address) == ["mira@example.com"])
    }

    // MARK: The Starred section

    private var starred: [Nimbra.MailThread] {
        (1...5).map { thread("s\($0)", starred: true) } + [thread("plain")]
    }

    private func shown(_ app: AppModel, keeping: Set<Nimbra.MailThread.ID> = []) -> [String] {
        app.inboxLayout(starred, starredFirst: true, keeping: keeping).starred?.map(\.id.thread) ?? []
    }

    @Test func theSectionListsTheNewestThree() async {
        let app = await app(threads: starred)
        let layout = app.inboxLayout(starred, starredFirst: true)
        #expect(shown(app) == ["s1", "s2", "s3"])
        #expect(layout.hasMoreStarred)
        #expect(layout.isStarredMarked)
        #expect(layout.groups.flatMap(\.threads).map(\.id.thread) == ["plain"])
    }

    @Test func threeAndFewerHaveNoShowAll() async {
        let app = await app()
        let layout = app.inboxLayout(Array(starred.prefix(3)), starredFirst: true)
        #expect(layout.starred?.count == 3)
        #expect(!layout.hasMoreStarred)
        #expect(layout.isStarredMarked)
    }

    @Test func theOpenAndPickedOnesStayListed() async {
        let app = await app(threads: starred)
        #expect(shown(app, keeping: [.init(account: "g1", thread: "s5")]) == ["s1", "s2", "s3", "s5"])
        app.selection = ThreadSelection(key: Self.inbox, ids: [.init(account: "g1", thread: "s4")])
        #expect(shown(app) == ["s1", "s2", "s3", "s4"])
    }

    @Test func offTheSectionIsAsBefore() async {
        let app = await app(on: false, threads: starred)
        let layout = app.inboxLayout(starred, starredFirst: true)
        #expect(layout.starred?.count == 5)
        #expect(!layout.hasMoreStarred)
        #expect(!layout.isStarredMarked)
    }

    @Test func withoutCollapseTheSectionListsEveryOne() async {
        let app = await app(collapse: false, threads: starred)
        let layout = app.inboxLayout(starred, starredFirst: true)
        #expect(layout.starred?.count == 5)
        #expect(!layout.hasMoreStarred)
        #expect(layout.isStarredMarked)
    }

    @Test func collapseCutsTheSectionWithoutStarredSenders() async {
        let app = await app(on: false, collapse: true, threads: starred)
        let layout = app.inboxLayout(starred, starredFirst: true)
        #expect(layout.starred?.map(\.id.thread) == ["s1", "s2", "s3"])
        #expect(layout.hasMoreStarred)
        #expect(!layout.isStarredMarked)
    }

    @Test func collapsedWithoutStarredSendersSteppingGoesAsShown() async {
        // A plain one dated between the starred: on screen it is under them.
        let rows = [thread("s1", starred: true), thread("plain"), thread("s2", starred: true)]
        let app = await app(on: false, collapse: true, threads: rows)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        #expect(app.neighbours(of: rows[0].id, in: .inbox).next == rows[2].id)
    }

    @Test func showAllUnderUnreadKeepsTheFilter() async {
        var rows = starred
        rows[1].isUnread = true
        rows[4].isUnread = true
        let app = await app(threads: rows)
        let key = ListingKey(account: "g1", mailbox: .starred)
        app.listings[key] = Listing(threads: Array(rows.prefix(5)))
        app.inboxFilter = .unread
        app.showAllStarred()
        #expect(app.requestedList == .listing(key))
        #expect(app.threads(in: .listing(key)).map(\.id.thread) == ["s2", "s5"])
        #expect(app.shownThreads(in: key).map(\.id.thread) == ["s2", "s5"])
    }

    @Test func underUnreadTheSectionStaysCutAndShowAllWithoutItFiltersNothing() async {
        let rows = starred.map { row in
            var row = row
            row.isUnread = row.id.thread != "s1"
            return row
        }
        let app = await app(threads: rows)
        let key = ListingKey(account: "g1", mailbox: .starred)
        app.listings[key] = Listing(threads: Array(rows.prefix(5)))
        app.inboxFilter = .unread
        let layout = app.inboxLayout(app.threads(in: .inbox), starredFirst: true)
        #expect(layout.starred?.map(\.id.thread) == ["s2", "s3", "s4"])
        app.inboxFilter = .all
        app.showAllStarred()
        app.inboxFilter = .unread
        #expect(app.threads(in: .listing(key)).count == 5)
    }

    @Test func steppingAndSelectAllKeepToTheListed() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        #expect(app.readingOrder(in: .inbox).map(\.thread) == ["s1", "s2", "s3", "plain"])
        let open = Nimbra.MailThread.ID(account: "g1", thread: "s5")
        #expect(app.readingOrder(in: .inbox, current: open).map(\.thread) == ["s1", "s2", "s3", "s5", "plain"])
        #expect(app.selectableThreads(in: Self.inbox).map(\.id.thread) == ["s1", "s2", "s3", "plain"])
    }

    @Test func theThreadColumnStepsOverTheHiddenOnes() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        let third = Nimbra.MailThread.ID(account: "g1", thread: "s3")
        #expect(app.neighbours(of: third, in: .inbox).next?.thread == "plain")
        let hidden = Nimbra.MailThread.ID(account: "g1", thread: "s5")
        #expect(app.neighbours(of: hidden, in: .inbox).previous?.thread == "s3")
    }

    @Test func handlingTheLastShownGoesToTheOneThatMovesUp() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        let third = Nimbra.MailThread.ID(account: "g1", thread: "s3")
        let plain = Nimbra.MailThread.ID(account: "g1", thread: "plain")
        #expect(app.following(third, in: .inbox)?.thread == "s4")
        #expect(app.nextAfterHandling(third, in: .inbox, next: plain)?.thread == "s4")
    }

    @Test func handlingAnotherOneGoesOnAsBefore() async {
        for on in [true, false] {
            let app = await app(on: on, threads: starred)
            app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
            let second = Nimbra.MailThread.ID(account: "g1", thread: "s2")
            let third = Nimbra.MailThread.ID(account: "g1", thread: "s3")
            #expect(app.following(second, in: .inbox) == third)
            #expect(app.nextAfterHandling(second, in: .inbox, next: third) == third)
            // Opened past the three (kept listed): nothing moves up.
            let fifth = Nimbra.MailThread.ID(account: "g1", thread: "s5")
            #expect(app.following(fifth, in: .inbox)?.thread == "plain")
        }
    }

    @Test func selectAllInTheFlatMailboxListTakesEveryThread() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        app.beginSelecting(in: Self.inbox, flat: true)
        #expect(app.selectableThreads(in: Self.inbox).count == starred.count)
    }

    @Test func selectAllInTheSidebarsAllInboxesTakesEveryThread() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.accounts = [Fixture.gmail, Fixture.imap] }
        let app = await app(engine)
        app.inboxMergesAccounts = true
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        app.listings[.allInboxes] = Listing(threads: starred)
        app.beginSelecting(in: .listing(.allInboxes))
        await app.selectAll()
        #expect(app.selectedThreads.count == starred.count)
        app.deselectAll()
        app.toggleSelected(.init(account: "g1", thread: "s1"))
        app.extendSelection(to: .init(account: "g1", thread: "s5"))
        #expect(app.selectedThreads.count == 5)
    }

    @Test func selectAllInTheInboxColumnKeepsToTheListed() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        app.beginSelecting(in: .inbox)
        await app.selectAll()
        #expect(app.selectedThreads.map(\.id.thread) == ["s1", "s2", "s3", "plain"])
    }

    @Test func theThreadColumnGoesInTheOrderShown() async {
        // Starred a b c d, and x between c and d by date: d is left to Show all.
        let mixed = ["a", "b", "c", "x", "d"].enumerated().map {
            thread($1, starred: $1 != "x", date: .now.addingTimeInterval(TimeInterval(-$0)))
        }
        let id = { (name: String) in Nimbra.MailThread.ID(account: "g1", thread: name) }
        for on in [true, false] {
            let app = await app(on: on, threads: mixed)
            app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
            // Off, as before.
            #expect(app.neighbours(of: id("c"), in: .inbox).next == id("x"))
            guard on else { continue }
            #expect(app.following(id("c"), in: .inbox) == id("d"))
            #expect(app.nextAfterHandling(id("c"), in: .inbox, next: id("x")) == id("d"))
            #expect(app.neighbours(of: id("d"), in: .inbox).next == id("x"))
            #expect(app.neighbours(of: id("x"), in: .inbox).previous == id("c"))
        }
    }

    @Test func steppingOverAGroupKeepsToTheStarredSectionFirst() async {
        let rows = [("a", true), ("g1", false), ("g2", false), ("x", false), ("b", true)].enumerated().map {
            thread(
                $1.0, from: $1.0.hasPrefix("g") ? "shop@example.com" : "\($1.0)@example.com", starred: $1.1,
                date: .now.addingTimeInterval(TimeInterval(-$0)))
        }
        let id = { (name: String) in Nimbra.MailThread.ID(account: "g1", thread: name) }
        let engine = FakeEngine()
        engine.state.withLock { $0.preferences.groupBySender = true }
        let app = await app(engine, threads: rows)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        #expect(app.entries(in: Self.inbox, threads: rows).map(\.threads.count) == [1, 2, 1, 1])
        #expect(app.neighbours(of: id("a"), in: .inbox).next == id("b"))
        #expect(app.following(id("a"), in: .inbox) == id("b"))
        #expect(app.neighbours(of: id("x"), in: .inbox).previous == id("b"))
    }

    @Test func selectAllTakesTheOpenOneListedPastTheThree() async {
        let app = await app(threads: starred)
        app.deviceDefaults.set(InboxType.starredFirst.rawValue, forKey: InboxType.key)
        app.openInList = .init(account: "g1", thread: "s5")
        app.beginSelecting(in: .inbox)
        await app.selectAll()
        #expect(app.selectedThreads.map(\.id.thread) == ["s1", "s2", "s3", "s5", "plain"])
    }

    // MARK: A check that found changes

    @Test func aCheckListsAgainWithStarredSendersAndNoFilters() async {
        for (on, listed, lists) in [(true, true, true), (false, true, false), (true, false, false)] {
            let engine = FakeEngine()
            engine.state.withLock { state in
                state.accounts = [Fixture.gmail]
                state.preferences.starredSendersOn = on
                if listed { state.starredSenders = [StarredSenderEntry(address: "mira@example.com", sinceMs: 0)] }
            }
            let app = Fixture.app(engine)
            await app.start()
            app.isInFront = true
            engine.state.withLock {
                $0.changes["g1"] = SyncResult(cursor: "c", changedThreads: ["t"], newUnreadInbox: [], named: [], moreNew: 0, notify: true, expired: false)
            }
            await app.checkForNewMail(canAsk: false)
            let calls = engine.calls
            let after = calls.suffix(from: calls.firstIndex { $0.hasPrefix("check g1") }!)
            #expect(after.contains("refresh g1") == lists, "on \(on), listed \(listed)")
        }
    }

    @Test func movingOutOfBlockedReadsTheListAgain() async {
        let engine = FakeEngine()
        let app = await app(engine)
        // The engine stars the sender again on the way back.
        engine.state.withLock { $0.starredSenders = [StarredSenderEntry(address: "mira@example.com", sinceMs: 0)] }
        _ = await app.moveToInbox(Self.id)
        #expect(app.isStarredSender("mira@example.com"))
    }

    @Test func showAllOpensStarredOfTheShownInbox() async {
        let app = await app()
        app.showAllStarred()
        #expect(app.requestedList == .listing(ListingKey(account: "g1", mailbox: .starred)))
    }

    @Test func showAllFromAllInboxesOpensEveryAccountsStarred() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.accounts = [Fixture.gmail, Fixture.imap] }
        let app = await app(engine)
        app.inboxMergesAccounts = true
        app.showAllStarred()
        #expect(app.requestedList == .listing(.every(.starred)))
    }
}
