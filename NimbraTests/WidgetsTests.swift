import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What the Home Screen widgets show, Done and Undo from them, and their links.
@MainActor
struct WidgetsTests {
    private let clock = TestClock()

    private func signedIn(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        await app.updateWidgets()
        return app
    }

    /// Two inboxes: `a`, `c` in Gmail and `b` in the other, newest first a, b, c.
    private func twoInboxes() -> FakeEngine {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = [Fixture.row("a", unread: true, at: 300), Fixture.row("c", at: 100)]
            state.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("b", unread: true, at: 200)]
            state.fresh = [:]
            state.counts = [
                "g1": [LabelCount(labelId: "INBOX", unread: 1, total: 2)],
                "i1": [LabelCount(labelId: "INBOX", unread: 1, total: 1)],
            ]
            state.badge = 2
        }
        return engine
    }

    private func threads(_ app: AppModel) -> [String] {
        app.widgetStore.snapshot?.shown.conversations.map(\.id.thread) ?? []
    }

    private func id(_ account: String, _ thread: String) -> WidgetSnapshot.Conversation.ID { .init(account: account, thread: thread) }

    // MARK: What they show

    @Test func everyInboxNewestFirstWithItsCounts() async throws {
        let app = await signedIn(twoInboxes())
        let snapshot = try #require(app.widgetStore.snapshot)
        #expect(snapshot.conversations.map(\.id) == [id("g1", "a"), id("i1", "b"), id("g1", "c")])
        #expect(snapshot.unread == 2)
        #expect(snapshot.accounts.map(\.short) == ["Gmail", "Example"])
        #expect(snapshot.accounts.map(\.unread) == [1, 1])
        #expect(snapshot.accounts.allSatisfy { $0.color != nil })
        #expect(snapshot.conversations[0].subject == "Subject a")
    }

    @Test func theyAreDrawnAgainOnlyForSomethingNew() async {
        let app = await signedIn(twoInboxes())
        var drawn = 0
        app.widgetStore.reload = { drawn += 1 }
        await app.updateWidgets()
        #expect(drawn == 0)
    }

    @Test func aMutedAccountIsLeftOut() async {
        let app = await signedIn(twoInboxes())
        await app.setNotifies(false, for: "i1")
        #expect(threads(app) == ["a", "c"])
        #expect(app.widgetStore.snapshot?.accounts.map(\.id) == ["g1"])
    }

    @Test func aWidgetSetToASpaceShowsOnlyIts() async throws {
        let app = await signedIn(twoInboxes())
        let work = try #require(await app.addSpace(name: "Work", icon: nil, color: nil, moving: ["i1"], shows: false))
        await app.updateWidgets()
        let snapshot = try #require(app.widgetStore.snapshot)
        #expect(snapshot.spaces.map(\.name).contains("Work"))
        #expect(snapshot.of(space: work).conversations.map(\.id.thread) == ["b"])
        #expect(snapshot.of(space: work).unread == 1)
        #expect(snapshot.of(space: nil).conversations.count == 3)
        #expect(snapshot.of(space: "deleted").conversations.count == 3)
    }

    @Test func aMutedSpaceShowsOnlyWhereItWasChosen() async throws {
        let app = await signedIn(twoInboxes())
        let work = try #require(await app.addSpace(name: "Work", icon: nil, color: nil, moving: ["i1"], shows: false))
        await app.muteSpace(work, muted: true)
        await app.updateWidgets()
        let snapshot = try #require(app.widgetStore.snapshot)
        #expect(snapshot.of(space: nil).conversations.map(\.id.thread) == ["a", "c"])
        #expect(snapshot.of(space: work).conversations.map(\.id.thread) == ["b"])
        // Its mail was not in the number of every account.
        let left = snapshot.without(id("i1", "b"), isUnread: true)
        #expect(left.unread == snapshot.unread)
        #expect(left.of(space: work).unread == 0)
    }

    @Test func withSpacesTheMailIsUnderThem() async throws {
        let app = await signedIn(twoInboxes())
        #expect(app.widgetStore.snapshot?.places.isEmpty == true)
        let work = try #require(await app.addSpace(name: "Work", icon: "briefcase", color: nil, moving: ["i1"], shows: false))
        await app.updateWidgets()
        let snapshot = try #require(app.widgetStore.snapshot)
        #expect(snapshot.places.map(\.unread) == [1, 1])
        #expect(snapshot.places.last?.icon == "briefcase")
        let groups = WidgetGroups(snapshot, places: snapshot.places, room: 6).groups
        #expect(groups.map { $0.conversations.map(\.id.thread) } == [["a", "c"], ["b"]])
        #expect(groups.last?.account.id == work)
        // The other Space muted, the one left still has its name.
        await app.muteSpace(work, muted: true)
        await app.updateWidgets()
        let left = try #require(app.widgetStore.snapshot).of(space: nil)
        #expect(left.places.count == 1)
        #expect(WidgetGroups(left, places: left.places, room: 6).groups.map(\.conversations.count) == [2])
    }

    @Test func aTapOnAWidgetSetToASpaceShowsIt() async throws {
        let app = await signedIn(twoInboxes())
        let work = try #require(await app.addSpace(name: "Work", icon: nil, color: nil, moving: ["i1"], shows: false))
        #expect(app.activeSpace != work)
        app.openNimbraLink(WidgetLink.space(work).url)
        await app.openingLink?.value
        #expect(app.activeSpace == work)
    }

    @Test func mailThatMayBeDecryptedShowsOnlyWhoWroteIt() async {
        let engine = twoInboxes()
        engine.state.withLock { state in
            state.ownKeys["g1"] = SecurityFixture.key("own")
            state.kept["a"] = NimbraCore.MailThread(id: "a", messages: [
                SecurityFixture.message(security: SecurityFixture.security(nil, .decrypted), protectedSubject: "Offer"),
            ])
            state.kept["c"] = NimbraCore.MailThread(id: "c", messages: [SecurityFixture.message()])
        }
        let app = await signedIn(engine)
        #expect(app.widgetStore.snapshot?.conversations.map(\.subject) == ["", "Subject b", "Subject c"])
    }

    @Test func nothingIsKeptOnceTheMailIsClearedOrTheLastAccountRemoved() async {
        let app = await signedIn(twoInboxes())
        await app.removeAccount("i1")
        #expect(threads(app) == ["a", "c"])
        await app.removeAccount("g1")
        #expect(app.widgetStore.snapshot == nil)
    }

    @Test func aKeyRemovedKeepsWhatItDecryptedHidden() async {
        let engine = twoInboxes()
        engine.state.withLock { state in
            state.ownKeys["g1"] = SecurityFixture.key("own")
            state.kept["a"] = NimbraCore.MailThread(id: "a", messages: [
                SecurityFixture.message(security: SecurityFixture.security(nil, .decrypted), protectedSubject: "Offer"),
            ])
        }
        let app = await signedIn(engine)
        engine.state.withLock { $0.ownKeys["g1"] = nil }
        await app.updateWidgets()
        // `c` is not kept here: it may have been decrypted too.
        #expect(app.widgetStore.snapshot?.conversations.map(\.subject) == ["", "Subject b", ""])
    }

    @Test func aLookBegunBeforeTheMailWasClearedBringsNothingBack() async {
        let app = await signedIn(twoInboxes())
        let look = Task { await app.updateWidgets() }
        await Task.yield()
        app.forgetWidgetMail()
        await look.value
        #expect(app.widgetStore.snapshot == nil)
    }

    @Test func anAccountsMailIsForgottenButWhatWasDone() async {
        let app = await signedIn(twoInboxes())
        await app.widgetPressed(id("g1", "a"), undoes: false)
        app.forgetWidgetMail(of: "g1")
        #expect(threads(app) == ["b"])
        #expect(app.widgetStore.snapshot?.held?.id == id("g1", "a"))
    }

    // MARK: Done and Undo

    @Test func newMailDoesNotPushOutWhatIsHeld() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        engine.state.withLock { state in
            let new = (1...9).map { Fixture.row("n\($0)", at: 1000 + Int64($0)) }
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = new + [Fixture.row("a", unread: true, at: 300)]
        }
        await app.updateWidgets()
        #expect(app.widgetStore.snapshot?.held?.id == id("g1", "a"))
        #expect(app.widgetStore.snapshot?.shown.unread == 1)
        await app.carryOutPress()
        #expect(engine.calls.contains("apply a done"))
    }

    @Test func doneIsKeptUntilTheEngineHasTakenIt() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.applyGate = gate }
        await app.widgetPressed(id("g1", "a"), undoes: false)
        let carrying = Task { await app.carryOutPress() }
        #expect(await eventually { app.widgetPressesUnderWay.contains(id("g1", "a")) })
        #expect(app.widgetStore.snapshot?.leaving.map(\.id) == [id("g1", "a")])
        #expect(threads(app) == ["b", "c"])
        gate.signal()
        await carrying.value
        #expect(app.widgetStore.snapshot?.leaving.isEmpty == true)
    }

    @Test func whatAnEndedAppLeftIsDoneTheNextTime() async throws {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        var snapshot = try #require(app.widgetStore.snapshot)
        snapshot.leaving = [.init(id: id("g1", "a"), sender: "", isUnread: true, since: clock.now)]
        app.widgetStore.show(snapshot)
        await app.carryOutLeftPress()
        #expect(engine.calls.contains("apply a done"))
        #expect(app.widgetStore.snapshot?.leaving.isEmpty == true)
    }

    @Test func doneLeavesAtOnceAndIsArchivedLater() async throws {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        #expect(threads(app) == ["b", "c"])
        #expect(app.widgetStore.snapshot?.shown.unread == 1)
        #expect(app.widgetStore.snapshot?.shown.accounts.map(\.unread) == [0, 1])
        #expect(!engine.calls.contains("apply a done"))
        // The app came to the front.
        await app.carryOutPress()
        #expect(engine.calls.contains("apply a done"))
        #expect(app.widgetStore.snapshot?.held == nil)
    }

    @Test func whatWasArchivedStaysOutUntilTheInboxIsRefreshedOrNewMailComes() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        await app.carryOutPress()
        // The engine's own list still has it.
        await app.updateWidgets()
        #expect(threads(app) == ["b", "c"])
        #expect(app.widgetStore.snapshot?.gone.map(\.id) == [id("g1", "a")])
        engine.state.withLock { state in
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = [Fixture.row("a", unread: true, at: 400), Fixture.row("c", at: 100)]
        }
        await app.updateWidgets()
        #expect(threads(app) == ["a", "b", "c"])
        #expect(app.widgetStore.snapshot?.gone.isEmpty == true)
    }

    @Test func aLateDoneIsNotForAReplyThatCameSince() async throws {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        engine.state.withLock { state in
            state.fresh[ListingKey(account: "g1", mailbox: .inbox)] = ThreadPage(
                threads: [Fixture.row("a", unread: true, at: 400), Fixture.row("c", at: 100)], nextPage: nil
            )
        }
        // As the app started again finds it, an hour later.
        var snapshot = try #require(app.widgetStore.snapshot)
        let row = try #require(snapshot.conversations.first)
        snapshot.leaving = [.init(id: row.id, sender: row.sender, isUnread: row.isUnread, since: clock.now.addingTimeInterval(-3600), date: row.date)]
        app.widgetStore.show(snapshot)
        await app.carryOutLeftPress()
        #expect(!engine.calls.contains("apply a done"))
        #expect(threads(app) == ["a", "b", "c"])
    }

    @Test func withoutAWidgetNothingIsKept() async {
        let app = await signedIn(twoInboxes())
        app.widgetStore.isUsed = { false }
        await app.updateWidgets()
        #expect(app.widgetStore.snapshot == nil)
    }

    @Test func startedInTheBackgroundTheyFollowThePreferences() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        app.hasReadPreferences = false
        app.preferences.conversations.toggle()
        let kept = engine.preferences().conversations
        await app.updateWidgets()
        #expect(app.preferences.conversations == kept)
    }

    @Test func undoBringsItBackAndNothingIsArchived() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        await app.widgetPressed(id("g1", "a"), undoes: true)
        #expect(threads(app) == ["a", "b", "c"])
        #expect(app.widgetStore.snapshot?.shown.unread == 2)
        await app.carryOutPress()
        #expect(!engine.calls.contains("apply a done"))
    }

    @Test func anotherDoneCarriesOutTheOneBefore() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        await app.widgetPressed(id("i1", "b"), undoes: false)
        #expect(threads(app) == ["c"])
        #expect(app.widgetStore.snapshot?.held?.id == id("i1", "b"))
        for _ in 0..<200 where !engine.calls.contains("apply a done") { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(engine.calls.contains("apply a done"))
        #expect(!engine.calls.contains("apply b done"))
    }

    @Test func aRefusedDoneIsBack() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "a"), undoes: false)
        engine.state.withLock { $0.failures["apply"] = (.NotFound, 1) }
        await app.carryOutPress()
        #expect(threads(app) == ["a", "b", "c"])
    }

    @Test func whatIsHeldStaysOutOfALaterLook() async {
        let app = await signedIn(twoInboxes())
        await app.widgetPressed(id("g1", "a"), undoes: false)
        await app.updateWidgets()
        #expect(threads(app) == ["b", "c"])
        #expect(app.widgetStore.snapshot?.shown.unread == 1)
    }

    @Test func onlyAConversationTheyShowCanBeDone() async {
        let engine = twoInboxes()
        let app = await signedIn(engine)
        await app.widgetPressed(id("g1", "other"), undoes: false)
        #expect(app.widgetStore.snapshot?.held == nil)
    }

    // MARK: Links

    @Test func linksReadBack() throws {
        let links: [WidgetLink] = [
            .inbox, .space("s 1&"), .account("g1"), .conversation(id("g1", "a+b/c =&"), replies: false), .conversation(id("g1", "a"), replies: true),
        ]
        for link in links { #expect(WidgetLink(link.url) == link) }
        #expect(WidgetLink.conversation(id("g1", "a"), replies: true).url.absoluteString == "nimbra://inbox/g1?thread=a&reply")
        #expect(WidgetLink(try #require(URL(string: "nimbra://message/abc"))) == nil)
        #expect(WidgetLink(try #require(URL(string: "mailto:ana@example.com"))) == nil)
    }

    @Test func aTapOpensTheConversation() async {
        let engine = twoInboxes()
        engine.state.withLock { $0.remote["i1", default: [:]]["b"] = Fixture.row("b") }
        let app = await signedIn(engine)
        app.openNimbraLink(WidgetLink.conversation(id("i1", "b"), replies: false).url)
        await app.openingLink?.value
        #expect(app.notifiedThread?.id == MailThread.ID(account: "i1", thread: "b"))
    }

    @Test func aTapOnAWidgetAsksForTheInbox() async {
        let app = await signedIn(twoInboxes())
        app.showsSettings = true
        app.openNimbraLink(WidgetLink.inbox.url)
        await app.openingLink?.value
        #expect(!app.showsSettings)
        #expect(app.asksForInbox == 1)
    }

    // MARK: Accounts

    @Test func namesTellAccountsApart() {
        let names = WidgetAccountNames.of([
            ("", "ana@gmail.com"), ("", "ana@northwind.co.uk"), ("", "press@northwind.co.uk"), ("Studio", "hi@example.com"),
        ])
        #expect(names.map(\.short) == ["Gmail", "ana@northwind", "press@northwind", "Studio"])
        #expect(names.map(\.letter) == ["G", "A", "P", "S"])
    }

    @Test func groupsShareTheRoomAndCountTheRest() {
        func account(_ id: String, _ unread: Int) -> WidgetSnapshot.Account { .init(id: id, name: id, short: id, letter: id, unread: unread) }
        func row(_ account: String, _ thread: String, _ at: Double) -> WidgetSnapshot.Conversation {
            .init(id: id(account, thread), sender: "", subject: "", date: Date(timeIntervalSince1970: at), isUnread: false, initials: "", tone: [])
        }
        var snapshot = WidgetSnapshot(accounts: [account("1", 0), account("2", 1), account("3", 0), account("4", 5)])
        snapshot.conversations = [row("2", "a", 9), row("2", "b", 8), row("2", "c", 7), row("2", "d", 6), row("1", "e", 5), row("3", "f", 4), row("4", "g", 3)]
        for row in snapshot.conversations { snapshot.newest[row.id.account] = max(row.date, snapshot.newest[row.id.account] ?? .distantPast) }
        let groups = WidgetGroups(snapshot, room: 6)
        #expect(groups.groups.map(\.account.id) == ["2", "1", "3"])
        #expect(groups.groups.map(\.conversations.count) == [3, 1, 1])
        #expect(groups.rest.map(\.id) == ["4"])
        snapshot.accounts = [account("2", 1)]
        #expect(WidgetGroups(snapshot, room: 6).groups.isEmpty)
    }
}
