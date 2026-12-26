import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// An account's settings, as on the Mac: turned off and on, muted, Always Bcc, the folders
/// for each job, shared mailboxes, and a Space kept off the badge. No network, no Keychain.
@MainActor
struct AccountSettingsTests {
    private static let two = [Fixture.gmail, Fixture.microsoft]

    private func started(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        return app
    }

    // MARK: Off and on

    @Test func anAccountTurnedOffIsLeftOutEverywhereButSettings() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        await app.refresh(ListingKey(account: "g1", mailbox: .inbox))
        app.notificationStore.setCursor("c1", for: "g1")
        #expect(app.canTurnOff("g1"))

        #expect(await app.turnAccountOff("g1"))
        #expect(app.accounts.map(\.id) == ["o1"])
        #expect(app.allAccounts.map(\.id) == ["g1", "o1"])
        #expect(app.spaceAccounts.map(\.id) == ["o1"])
        #expect(app.accountID == "o1")
        #expect(app.defaultFrom == "o1")
        #expect(app.isQuiet("g1"))
        #expect(!app.listings.keys.contains { $0.account == "g1" })
        // Turned on later, it starts afresh rather than notifying about all it missed.
        #expect(app.notificationStore.cursor("g1") == nil)
        #expect(app.switchingAccounts.isEmpty)

        // Nothing asks the engine for it any more.
        let before = engine.calls.count
        await app.checkForNewMail(canAsk: false)
        await app.refreshInbox()
        #expect(!engine.calls.dropFirst(before).contains { $0.contains(" g1") })

        await app.turnAccountOn("g1")
        #expect(app.accounts.map(\.id) == ["g1", "o1"])
        #expect(engine.calls.contains("turnAccountOn g1"))
        #expect(!app.isQuiet("g1"))
    }

    @Test func theLastAccountStaysOn() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await started(engine)
        #expect(!app.canTurnOff("g1"))
        #expect(await app.turnAccountOff("g1") == false)
        #expect(app.alert == .invalid(AppModel.lastAccountOn))
        #expect(app.accounts.map(\.id) == ["g1"])
        #expect(!engine.calls.contains("turnAccountOff g1"))
    }

    @Test func anAccountStillSendingStaysOn() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        engine.fail("turnAccountOff", with: .Invalid(message: "A message from this account is still being sent. Try again once it has gone."))
        #expect(await app.turnAccountOff("g1") == false)
        #expect(app.alert == .invalid(AppModel.stillSending))
        #expect(app.accounts.count == 2)
    }

    @Test func whatIsBeingWrittenIsSavedBeforeTheAccountIsTurnedOff() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        await app.compose()
        let composer = try #require(app.composer)
        composer.subject = "Half written"
        composer.changed()

        // It cannot be saved: the account stays on, and the message open.
        engine.fail("saveDraft", with: .Offline)
        #expect(await app.turnAccountOff("g1") == false)
        #expect(app.composer != nil)
        #expect(!engine.calls.contains("turnAccountOff g1"))

        #expect(await app.turnAccountOff("g1"))
        #expect(app.composer == nil)
        #expect(engine.state.withLock { $0.savedDrafts.map(\.subject) } == ["Half written"])
    }

    /// An engine whose draft saves wait for `gate`, saying the subject of each as it starts.
    private func holdingSaves(_ engine: FakeEngine) -> (DispatchSemaphore, AsyncStream<String>) {
        let gate = DispatchSemaphore(value: 0)
        let (started, starting) = AsyncStream.makeStream(of: String.self)
        engine.state.withLock { state in
            state.saveGate = gate
            state.saveStarted = starting
        }
        return (gate, started)
    }

    /// Lets time pass on `clock` until the account is turned off, or was refused.
    private func finishSwitching(_ app: AppModel, _ clock: TestClock) async -> Bool {
        await eventually {
            clock.advance(by: .milliseconds(200))
            return app.switchingAccounts.isEmpty
        }
    }

    @Test func aMessageClosedWhileItSavesKeepsItsTextWhenTheAccountIsTurnedOff() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        let (gate, saves) = holdingSaves(engine)
        var started = saves.makeAsyncIterator()
        await app.compose()
        let composer = try #require(app.composer)
        composer.subject = "First words"
        composer.changed()

        // A save is out, more is typed, and it is closed before the save is back.
        let save = Task { await app.saveDraft(composer) }
        #expect(await started.next() == "First words")
        composer.subject = "First words and the last"
        composer.changed()
        app.close(composer)
        #expect(app.composer == nil)

        let sleeping = clock.sleeping
        let off = Task { await app.turnAccountOff("g1") }
        // Both the closing and the turning off wait for the save, without asking the engine.
        #expect(await eventually { clock.sleeping >= sleeping + 2 })
        #expect(!engine.calls.contains("turnAccountOff g1"))

        gate.signal()
        #expect(await started.next() == "First words and the last")
        #expect(!engine.calls.contains("turnAccountOff g1"))
        gate.signal()
        #expect(await finishSwitching(app, clock))
        await save.value
        #expect(await off.value)
        #expect(engine.state.withLock { $0.savedDrafts.map(\.subject) } == ["First words", "First words and the last"])
        #expect(app.accounts.map(\.id) == ["o1"])
    }

    @Test func aClosedMessageThatCouldNotBeSavedKeepsTheAccountOn() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        let (gate, saves) = holdingSaves(engine)
        var started = saves.makeAsyncIterator()
        await app.compose()
        let composer = try #require(app.composer)
        composer.subject = "Half written"
        composer.changed()
        engine.fail("saveDraft", with: .Offline)
        app.close(composer)
        #expect(await started.next() == "Half written")

        let off = Task { await app.turnAccountOff("g1") }
        #expect(await eventually { app.switchingAccounts.contains("g1") })
        gate.signal()
        #expect(await finishSwitching(app, clock))
        #expect(await off.value == false)
        #expect(app.alert == .offline)
        #expect(app.accounts.map(\.id) == ["g1", "o1"])
        #expect(!engine.calls.contains("turnAccountOff g1"))

        // Its text is not lost: it is open again once Settings closes.
        app.settingsClosed()
        #expect(app.composer === composer)
        #expect(composer.subject == "Half written")
        #expect(app.unsavedComposers.isEmpty)
    }

    @Test func whatIsTypedWhileAnOpenMessageSavesIsSavedToo() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        let (gate, saves) = holdingSaves(engine)
        var started = saves.makeAsyncIterator()
        await app.compose()
        let composer = try #require(app.composer)
        composer.subject = "One"
        composer.changed()

        let off = Task { await app.turnAccountOff("g1") }
        #expect(await started.next() == "One")
        composer.subject = "One and two"
        composer.changed()
        gate.signal()
        #expect(await started.next() == "One and two")
        #expect(!engine.calls.contains("turnAccountOff g1"))
        gate.signal()
        #expect(await finishSwitching(app, clock))
        #expect(await off.value)
        #expect(app.composer == nil)
        #expect(engine.state.withLock { $0.savedDrafts.last?.subject } == "One and two")
    }

    /// The editor's page can hand over its last words after the composer closed.
    @Test func whatArrivesAfterClosingIsSavedAtOnce() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        await app.compose()
        let composer = try #require(app.composer)
        app.close(composer)
        composer.subject = "Last words"
        app.composerChanged(composer)
        #expect(!app.closingComposers.isEmpty)
        // No pause to wait for: the test's clock stands still.
        #expect(await eventually { engine.state.withLock { $0.savedDrafts.map(\.subject) } == ["Last words"] })
    }

    // MARK: Mute

    @Test func theSwitchesKeptHereMoveToTheEngineOnce() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = Fixture.app(engine)
        app.notificationStore.mutedBeforeEngine = ["g1", "gone"]
        await app.start()
        #expect(!app.notifies("g1"))
        #expect(app.notifies("o1"))
        #expect(app.notificationStore.mutedBeforeEngine == nil)

        // Unmuted since, it stays so.
        await app.setNotifies(true, for: "g1")
        await app.reloadAccounts()
        #expect(app.notifies("g1"))
        #expect(engine.calls.filter { $0.hasPrefix("muteAccount") } == ["muteAccount g1 true", "muteAccount g1 false"])
    }

    @Test func theSwitchesStayHereWhenTheEngineCouldNotTakeThem() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = Fixture.app(engine)
        app.notificationStore.mutedBeforeEngine = ["g1"]
        engine.fail("muteAccount", with: .Failed(message: "The disk is full."), times: 10)
        await app.start()
        #expect(app.notificationStore.mutedBeforeEngine == ["g1"])
    }

    @Test func aRefusedSwitchGoesBack() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        engine.fail("muteAccount", with: .Failed(message: "The disk is full."))
        await app.setNotifies(false, for: "g1")
        #expect(app.notifies("g1"))
        #expect(app.alert == .failed("The disk is full."))
    }

    // MARK: Badge

    @Test func aSpaceKeptOffTheBadgeStillNotifies() throws {
        var book = SpaceBook()
        let work = try book.add(firstName: "Personal", name: "Work", icon: nil, color: nil)
        try book.put("o1", in: work)
        try book.hideFromBadge(work, true)
        #expect(!book.counts("o1"))
        #expect(!book.isMuted("o1"))
        #expect(book.counts("g1"))
        try book.hideFromBadge(work, false)
        #expect(book.counts("o1"))
    }

    // MARK: Always Bcc

    @Test func alwaysBccShowsInANewMessageAndGoesWithItsAccount() async throws {
        var gmail = Fixture.gmail
        gmail.alwaysBcc = ["log@example.com"]
        var microsoft = Fixture.microsoft
        microsoft.alwaysBcc = ["boss@example.com"]
        let engine = FakeEngine(accounts: [gmail, microsoft])
        let app = await started(engine)
        await app.compose()
        let composer = try #require(app.composer)
        #expect(composer.bcc == ["log@example.com"])
        #expect(composer.showsCcBcc)
        // Nothing the person wrote: it closes without a draft.
        #expect(!composer.hasContent)

        composer.add("ben@example.com", to: .bcc)
        await app.setFrom("o1", for: composer)
        #expect(composer.bcc == ["ben@example.com", "boss@example.com"])
        #expect(composer.hasContent)
    }

    @Test func alwaysBccIsNeverThereTwice() {
        let composer = Composer(kind: .reply, from: "g1")
        composer.to = ["LOG@example.com"]
        composer.applyAlwaysBcc(["log@example.com", "boss@example.com"])
        #expect(composer.bcc == ["boss@example.com"])
        // Only what was put in goes when From changes.
        composer.applyAlwaysBcc([])
        #expect(composer.to == ["LOG@example.com"])
        #expect(composer.bcc.isEmpty)
    }

    @Test func aReopenedDraftKeepsTheBccItWasSavedWith() async throws {
        var gmail = Fixture.gmail
        gmail.alwaysBcc = ["log@example.com", "boss@example.com"]
        let engine = FakeEngine(accounts: [gmail, Fixture.microsoft])
        engine.state.withLock {
            $0.draft = DraftMessage(id: "d5", threadId: "", to: "a@example.com", cc: "", bcc: "log@example.com", subject: "Hi", body: "x", quoted: nil, html: "<div>x</div>", attachments: [], reply: nil, from: nil)
        }
        let app = await started(engine)
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t5"))
        let composer = try #require(app.composer)
        // boss@ was removed for this message: it does not come back.
        #expect(composer.bcc == ["log@example.com"])
        await app.setFrom("o1", for: composer)
        #expect(composer.bcc.isEmpty)
    }

    @Test func addingToAlwaysBccTakesSeveralAndRefusesWhatIsNoAddress() async {
        let engine = FakeEngine(accounts: Self.two)
        let app = await started(engine)
        #expect(await app.addAlwaysBcc("log@example.com, boss@example.com", to: "g1") == .added)
        #expect(app.account("g1")?.alwaysBcc == ["log@example.com", "boss@example.com"])
        #expect(await app.addAlwaysBcc("not an address", to: "g1") == .refused(AppModel.notAnAddress))
        await app.removeAlwaysBcc("LOG@example.com", from: "g1")
        #expect(app.account("g1")?.alwaysBcc == ["boss@example.com"])
    }

    // MARK: Folders

    private static let folders = RoleFolders(
        roles: [
            RoleFolder(role: .archive, chosen: "f1", serverLabelId: "f1", serverLabelName: "Old mail"),
            RoleFolder(role: .trash, chosen: nil, serverLabelId: "bin", serverLabelName: "Bin"),
            RoleFolder(role: .spam, chosen: "gone", serverLabelId: "junk", serverLabelName: "Junk"),
        ],
        labels: [
            NimbraCore.Label(id: "f3", name: "travel"),
            NimbraCore.Label(id: "f2", name: "Receipts"),
            NimbraCore.Label(id: "bin", name: "Bin"),
            NimbraCore.Label(id: "s1", name: "Theirs", shared: SharedPlace(group: "g", name: "support@example.com")),
            NimbraCore.Label(id: "x1", name: "Fixed", fixed: true),
            NimbraCore.Label(id: "t1", name: "Tag", tag: true),
        ],
        isGmail: false
    )

    @Test func aJobIsOfferedTheAccountsOwnFreeFolders() {
        let folders = Self.folders
        // Not another's folder, a tag, a fixed one, or one doing another job; by name.
        #expect(folders.offered(.trash).map(\.id) == ["f2", "f3"])
        // The one picked is listed though it is no label while it does the job.
        #expect(folders.offered(.archive).map(\.name) == ["Old mail", "Receipts", "travel"])
        #expect(folders.picked(.archive)?.id == "f1")
        #expect(folders.serverName(.trash) == "Bin")
    }

    @Test func aPickedFolderGoneFromTheServerLeavesItsDefault() {
        let folders = Self.folders
        #expect(folders.isMissing(.spam))
        #expect(folders.picked(.spam) == nil)
        #expect(folders.serverName(.spam) == "Junk")
        #expect(!folders.isMissing(.archive))
    }

    // MARK: Shared mailboxes

    @Test func sharedFoldersAreListedApartFromTheAccountsOwn() async throws {
        let engine = FakeEngine(accounts: Self.two)
        let place = { (role: SharedRole?) in SharedPlace(group: "shared1", name: "support@example.com", role: role) }
        engine.state.withLock { state in
            state.labels["o1"] = [
                NimbraCore.Label(id: "own", name: "Clients"),
                NimbraCore.Label(id: "s-sent", name: "Sent Items", shared: place(.sent)),
                NimbraCore.Label(id: "s-in", name: "Inbox", shared: place(.inbox)),
                NimbraCore.Label(id: "s-c", name: "Clients", shared: place(nil)),
                NimbraCore.Label(id: "s-c2", name: "Clients/New", shared: place(nil)),
            ]
            state.counts["o1"] = [LabelCount(labelId: "s-in", unread: 4, total: 9)]
        }
        let app = await started(engine)
        await app.showMailboxes("o1")
        #expect(app.labels("o1").map(\.id) == ["own"])
        let mailbox = try #require(app.sharedMailboxes("o1").first)
        #expect(mailbox.name == "support@example.com")
        #expect(mailbox.places.map(\.id) == ["s-in", "s-sent"])
        #expect(mailbox.folders.map(\.own) == ["Clients", "New"])
        #expect(app.count(mailbox.places[0], in: "o1") == 4)
        #expect(engine.state.withLock { $0.countsAsked }.contains("s-in"))
    }

    @Test func aSharedMailboxIsCheckedBeforeMicrosoftIsAsked() async {
        var microsoft = Fixture.microsoft
        microsoft.sharedMailboxes = ["support@example.com"]
        let engine = FakeEngine(accounts: [microsoft])
        let app = await started(engine)
        #expect(await app.addSharedMailbox("nobody", to: "o1") == .refused(AppModel.notAnAddress))
        for address in ["ANA@outlook.com", "Support@example.com"] {
            guard case .refused = await app.addSharedMailbox(address, to: "o1") else {
                Issue.record("\(address) was not refused")
                continue
            }
        }
        #expect(!engine.calls.contains { $0.hasPrefix("addSharedMailbox") })

        #expect(await app.addSharedMailbox(" sales@example.com ", to: "o1") == .added)
        #expect(app.account("o1")?.sharedMailboxes == ["support@example.com", "sales@example.com"])
        await app.removeSharedMailbox("support@example.com", from: "o1")
        #expect(app.account("o1")?.sharedMailboxes == ["sales@example.com"])

        engine.fail("addSharedMailbox", with: .Failed(message: "no"))
        guard case .refused(let words) = await app.addSharedMailbox("hr@example.com", to: "o1") else {
            Issue.record("a mailbox Microsoft refused was added")
            return
        }
        #expect(words.contains("hr@example.com"))
    }

    // MARK: Split Inbox

    @Test func updatesCountsForumsAndSocialToo() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.categories["g1"] = FakeEngine.categories(.categories)
            state.counts["g1"] = [
                LabelCount(labelId: "CATEGORY_UPDATES", unread: 1, total: 1),
                LabelCount(labelId: "CATEGORY_FORUMS", unread: 2, total: 2),
                LabelCount(labelId: "CATEGORY_SOCIAL", unread: 3, total: 3),
            ]
        }
        let app = await started(engine)
        await app.refresh(ListingKey(account: "g1", mailbox: .inbox))
        #expect(app.unreadCount(.updates) == 6)
        #expect(app.count(.split(category: .updates), in: "g1") == 6)
    }

    // MARK: Errors

    @Test func aProtectedMessageThatCannotGoSaysWhy() {
        let missing = MailError(NimbraError.Protection(problem: .missingKeys(scheme: .openPgp, addresses: ["ana@example.com"])))
        #expect(missing.message == "Can’t encrypt for ana@example.com: there is no OpenPGP key for them yet.")
        #expect(MailError(NimbraError.KeyImport(problem: .wrongPassphrase)) == .keyImport(.wrongPassphrase))
    }
}
