import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Spaces on the fake engine (`SpaceBook`, as the engine keeps them): what is scoped to the
/// Space shown, where a Space opens, muting, deleting, From, the dots, notifications and
/// backups.
@MainActor
struct SpacesTests {
    /// Three accounts: Gmail and IMAP stay in Personal (the first Space, shown), Microsoft
    /// goes to Work.
    private func spaced(_ engine: FakeEngine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])) async -> (AppModel, FakeEngine) {
        let app = Fixture.app(engine)
        await app.start()
        await app.addSpace(name: "Work", icon: "briefcase", color: nil, moving: ["o1"], shows: false)
        return (app, engine)
    }

    private func id(_ app: AppModel, _ name: String) -> String {
        app.spaces.first { $0.name == name }?.id ?? ""
    }

    // MARK: New Space

    @Test func noSpacesListsEveryAccount() async {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, Fixture.imap]))
        await app.start()
        #expect(!app.hasSpaces)
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1"])
        #expect(!app.isInEmptySpace)
    }

    @Test func theFirstSpaceLeavesTheOthersInPersonal() async {
        let (app, engine) = await spaced()
        #expect(app.spaces.map(\.name) == [AppModel.firstSpaceName, "Work"])
        #expect(app.spaces.last?.icon == "briefcase")
        #expect(app.spaces.first?.icon == "house")
        #expect(engine.calls.contains("makeSpace \(AppModel.firstSpaceName) Work"))
        #expect(app.account("o1")?.space == id(app, "Work"))
        #expect(app.account("g1")?.space == id(app, AppModel.firstSpaceName))
        // Made from Settings: not shown.
        #expect(app.activeSpace == id(app, AppModel.firstSpaceName))
    }

    @Test func theFirstSpaceWithEveryAccountStandsAlone() async {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, Fixture.imap]))
        await app.start()
        await app.addSpace(name: "Work", icon: "briefcase", color: nil, moving: ["g1", "i1"], shows: true)
        #expect(app.spaces.map(\.name) == ["Work"])
        #expect(app.activeSpace == id(app, "Work"))
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1"])
    }

    @Test func newSpaceFromThePlusIsShown() async {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft]))
        await app.start()
        await app.addSpace(name: "Work", icon: nil, color: nil, moving: ["o1"], shows: true)
        #expect(app.activeSpace == id(app, "Work"))
        #expect(app.accountID == "o1")
    }

    @Test func aNameIsCutAsTheEngineKeepsItNeverHalfAnEmoji() {
        let longest = Int(NimbraCore.spaceNameChars())
        let family = "👨‍👩‍👧" // five Unicode scalars, one character
        let almost = String(repeating: "a", count: longest - 1)
        #expect(SpaceName.fitting(almost + family) == almost)
        #expect(SpaceName.fitting(String(repeating: "a", count: longest + 3)).count == longest)
        #expect(SpaceName.fitting("Side\nproject") == "Sideproject")
        #expect(SpaceName.fitting(family + "Home") == family + "Home")
    }

    @Test func aNewSpaceTakesTheFirstColourNoSpaceHas() async {
        let (app, _) = await spaced()
        let palette = AppModel.palette.map(\.hex)
        #expect(app.newSpaceColor == palette.first)
        await app.updateSpace(id(app, "Work"), name: "", icon: nil, color: palette.first)
        #expect(app.newSpaceColor == palette.dropFirst().first)
        // An empty name keeps the one it had.
        #expect(app.spaces.last?.name == "Work")
    }

    // MARK: Scoping

    @Test func scopedListsFollowTheSpace() async {
        let (app, _) = await spaced()
        app.inboxMergesAccounts = true
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1"])
        #expect(app.isInboxMerged)

        await app.switchSpace(id(app, "Work"))
        #expect(app.spaceAccounts.map(\.id) == ["o1"])
        #expect(app.accountID == "o1")
        // One account: no All inboxes, no merged inbox.
        #expect(!app.isInboxMerged)
        #expect(!app.showsEveryAccount)
        #expect(app.inboxKey == ListingKey(account: "o1", mailbox: .inbox))
        #expect(app.allInboxesUnread == app.inboxUnread("o1"))
    }

    @Test func fromOffersTheSpacesAccountsAndTheCurrentOne() async {
        let (app, _) = await spaced()
        await app.switchSpace(id(app, "Work"))
        #expect(app.fromAccounts(including: "o1").map(\.id) == ["o1"])
        // A reply to another Space's mail keeps its account in the menu.
        #expect(app.fromAccounts(including: "g1").map(\.id) == ["o1", "g1"])
        #expect(app.defaultFrom == "o1")
    }

    // MARK: Landing

    @Test func aSpaceOpensWhereItWasLeft() async {
        let (app, _) = await spaced()
        // Personal, on its IMAP account.
        await app.selectAccount("i1")
        app.showsEveryAccount = false
        await app.switchSpace(id(app, "Work"))
        await app.switchSpace(id(app, AppModel.firstSpaceName))
        #expect(app.accountID == "i1")
        #expect(!app.showsEveryAccount)
    }

    @Test func aSpaceWithSeveralOpensOnAllInboxesTheFirstTime() async {
        let (app, _) = await spaced()
        await app.switchSpace(id(app, "Work"))
        await app.setAccountSpace("g1", to: id(app, "Work"))
        // The account shown stayed: Work has two now, and opens on All inboxes next time.
        await app.switchSpace(id(app, AppModel.firstSpaceName))
        app.spacePlaces = SpacePlaceStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        await app.switchSpace(id(app, "Work"))
        #expect(app.showsEveryAccount)
        #expect(Set(app.spaceAccounts.map(\.id)) == ["g1", "o1"])
    }

    @Test func anEmptySpaceIsEmptyAndAMoveOpensItOnThatAccount() async {
        let (app, _) = await spaced()
        await app.addSpace(name: "Family", icon: "heart", color: nil, moving: [], shows: true)
        #expect(app.isInEmptySpace)
        #expect(app.inboxKey == nil)
        #expect(app.searchedAccount == nil)
        #expect(!app.showsEveryAccount)

        await app.setAccountSpace("i1", to: id(app, "Family"))
        #expect(!app.isInEmptySpace)
        #expect(app.activeSpace == id(app, "Family"))
        #expect(app.accountID == "i1")
    }

    @Test func anEmptySpaceFindsNothingNotTheLastSpacesResults() async {
        let (app, _) = await spaced()
        // A search in Personal found a thread of g1.
        app.searchResults = [Nimbra.MailThread(row: Fixture.row("p"), account: "g1")]
        app.searchNextPages = ["g1": "next"]
        await app.addSpace(name: "Family", icon: "heart", color: nil, moving: [], shows: true)
        #expect(app.isInEmptySpace)
        #expect(app.searchResults.isEmpty)
        #expect(app.searchNextPages.isEmpty)
        #expect(app.people.isEmpty)
        // Searching there finds nothing.
        await app.find("payout")
        #expect(app.searchResults.isEmpty)
    }

    @Test func theAccountShownMovedAwayIsFollowed() async {
        let (app, _) = await spaced()
        await app.selectAccount("g1")
        await app.setAccountSpace("g1", to: id(app, "Work"))
        #expect(app.activeSpace == id(app, "Work"))
        #expect(app.accountID == "g1")
    }

    @Test func theSpacesOnlyAccountMovedAwayIsFollowed() async {
        let (app, _) = await spaced()
        await app.switchSpace(id(app, "Work"))
        #expect(app.accountID == "o1")
        // Work's only account goes to Personal: Work is empty, and Personal shows it.
        await app.setAccountSpace("o1", to: id(app, AppModel.firstSpaceName))
        #expect(app.activeSpace == id(app, AppModel.firstSpaceName))
        #expect(app.accountID == "o1")
        #expect(!app.isInEmptySpace)
    }

    @Test func withoutSpacesANewOrderKeepsAllInboxes() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        var row = Fixture.row("t1")
        row.accountId = "g1"
        engine.state.withLock { $0.allInboxes = [row] }
        let app = Fixture.app(engine)
        await app.start()
        await app.showAllInboxes()
        let generation = app.spaceGeneration
        #expect(app.allInboxesListing?.threads.map(\.id.thread) == ["t1"])

        await app.moveAccounts(from: IndexSet(integer: 1), to: 0)
        #expect(app.accounts.map(\.id) == ["i1", "g1"])
        // Nothing of every account's lists was dropped for it.
        #expect(app.spaceGeneration == generation)
        #expect(app.allInboxesListing?.threads.map(\.id.thread) == ["t1"])
    }

    @Test func swipingStepsWithoutGoingRound() async {
        let (app, _) = await spaced()
        await app.stepSpace(by: -1)
        #expect(app.activeSpace == id(app, AppModel.firstSpaceName))
        await app.stepSpace(by: 1)
        #expect(app.activeSpace == id(app, "Work"))
        await app.stepSpace(by: 1)
        #expect(app.activeSpace == id(app, "Work"))
    }

    @Test(.timeLimit(.minutes(1)))
    func anEveryAccountLoadStartedInOneSpaceNeverLandsInAnother() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            state.counts["g1"] = [LabelCount(labelId: "INBOX", unread: 7, total: 9)]
            var row = Fixture.row("personal", unread: true)
            row.accountId = "g1"
            state.allInboxes = [row]
        }
        let (app, _) = await spaced(engine)
        #expect(app.inboxUnread("g1") == 7)

        // Personal's All inboxes, held on its way while Work is shown.
        let gate = DispatchSemaphore(value: 0)
        let (started, starting) = AsyncStream.makeStream(of: Mailbox.self)
        engine.state.withLock { state in
            state.everyGate = gate
            state.everyStarted = starting
        }
        let refreshing = Task { await app.refreshEvery(.inbox) }
        for await _ in started { break }
        engine.state.withLock { $0.everyGate = nil }
        await app.switchSpace(id(app, "Work"))
        gate.signal()
        await refreshing.value

        #expect(app.activeSpace == id(app, "Work"))
        // Nothing of it landed in Work: no rows, no refreshing mark, no unread.
        #expect(app.listings[.allInboxes]?.threads.contains { $0.id.thread == "personal" } != true)
        #expect(app.listings[.allInboxes]?.isRefreshing != true)
        #expect(app.inboxUnread("g1") == 7)
    }

    // MARK: Deleting

    @Test func deletingPersonalKeepsTheOtherWithEveryAccount() async {
        let (app, engine) = await spaced()
        await app.removeSpace(id(app, AppModel.firstSpaceName))
        #expect(engine.calls.contains { $0.hasPrefix("removeSpace") })
        #expect(app.spaces.map(\.name) == ["Work"])
        #expect(app.spaces.first?.icon == "briefcase")
        #expect(app.activeSpace == id(app, "Work"))
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1", "o1"])
        // The last one deleted: no Spaces.
        await app.removeSpace(id(app, "Work"))
        #expect(!app.hasSpaces)
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1", "o1"])
        #expect(app.accounts.allSatisfy { $0.space.isEmpty })
    }

    @Test func deletingTheSpaceShownOpensTheFirstLeft() async {
        let (app, _) = await spaced()
        await app.addSpace(name: "Side", icon: nil, color: nil, moving: ["i1"], shows: true)
        #expect(app.accountID == "i1")
        await app.removeSpace(id(app, "Side"))
        #expect(app.spaces.count == 2)
        #expect(app.activeSpace == id(app, AppModel.firstSpaceName))
        // Its account went to the first Space, shown now.
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1"])
    }

    // MARK: Muting and the dots

    @Test func aMutedSpacesAccountIsSilentAndALocalMuteStillWorks() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        let (app, _) = await spaced(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.loadNotificationSettings()
        await app.muteSpace(id(app, "Work"), muted: true)
        #expect(app.isQuiet("o1"))
        #expect(!app.isQuiet("g1"))

        let news = { (thread: String) in
            SyncResult(
                cursor: "c2", changedThreads: [thread], newUnreadInbox: [thread],
                named: [Fixture.row(thread, unread: true)], moreNew: 0, notify: true, expired: false
            )
        }
        engine.state.withLock { $0.changes = ["g1": news("a"), "o1": news("b")] }
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.map(\.id).contains("acct:g1:a"))
        #expect(!notifier.shown.map(\.id).contains("acct:o1:b"))

        // The account's own switch, off, still silences it.
        await app.setNotifies(false, for: "g1")
        #expect(app.isQuiet("g1"))
        await app.muteSpace(id(app, "Work"), muted: false)
        #expect(!app.isQuiet("o1"))
    }

    @Test func theDotSumsOnlyOtherSpacesUnread() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            state.counts["g1"] = [LabelCount(labelId: "INBOX", unread: 3, total: 9)]
            state.counts["i1"] = [LabelCount(labelId: "INBOX", unread: 2, total: 9)]
            state.counts["o1"] = [LabelCount(labelId: "INBOX", unread: 5, total: 9)]
        }
        let (app, _) = await spaced(engine)
        let personal = try #require(app.spaces.first)
        let work = try #require(app.spaces.last)
        // Never the shown one.
        #expect(app.spaceUnread(personal) == 0)
        #expect(app.spaceUnread(work) == 5)
        // Muted, it still counts (its dot is grey).
        await app.muteSpace(work.id, muted: true)
        let muted = try #require(app.spaces.last)
        #expect(muted.muted)
        #expect(app.spaceUnread(muted) == 5)
        await app.switchSpace(work.id)
        #expect(app.spaceUnread(personal) == 5)
    }

    // MARK: Notifications

    @Test func aNotificationOfAnotherSpacesAccountShowsItsSpace() async {
        let (app, _) = await spaced()
        #expect(app.activeSpace == id(app, AppModel.firstSpaceName))
        await app.answerNotification(id: "acct:o1:t1", action: "open")
        #expect(app.activeSpace == id(app, "Work"))
        #expect(app.accountID == "o1")
    }

    // MARK: Backup

    @Test func aBackupsSpacesShowOnceImported() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        #expect(!app.hasSpaces)
        // What the file brings, as the engine keeps it once imported.
        engine.state.withLock { state in
            _ = try? state.spaceBook.add(firstName: "Home", name: "Work", icon: nil, color: nil)
        }
        let review = BackupReview(accounts: ["ana@gmail.com"], added: [], missing: [], spaces: 2)
        engine.state.withLock { $0.backupReview = review }
        let done = await app.importSettingsBackup(PendingBackupImport(name: "Nimbra Settings.json", bytes: Data("{}".utf8), review: review))
        #expect(done?.spaces == 2)
        #expect(app.spaces.map(\.name) == ["Home", "Work"])
        #expect(!app.isInEmptySpace)
        #expect(app.spaceAccounts.map(\.id) == ["g1", "i1"])
    }
}
