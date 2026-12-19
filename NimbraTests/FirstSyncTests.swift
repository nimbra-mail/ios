import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The first-sync card: an account whose inbox has nothing kept and was never listed here.
@MainActor
struct FirstSyncTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)

    /// An engine whose `refreshMailbox` waits for `gate`, saying when it started.
    private func held(_ engine: FakeEngine) -> (DispatchSemaphore, AsyncStream<String>) {
        let gate = DispatchSemaphore(value: 0)
        let (started, starting) = AsyncStream.makeStream(of: String.self)
        engine.state.withLock { state in
            state.refreshGate = gate
            state.refreshStarted = starting
        }
        return (gate, started)
    }

    private func firstStart(_ started: AsyncStream<String>) async {
        for await _ in started { break }
    }

    @Test(.timeLimit(.minutes(1)))
    func showsForAnAccountWithNothingKeptAndHidesAfterTheRefresh() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.fresh[Self.inbox] = ThreadPage(threads: [Fixture.row("t1")], nextPage: nil) }
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.firstSync(for: Self.inbox) == .gmail)
        #expect(app.firstSync(for: Self.inbox)?.line == "Loading Gmail for the first time…")
        #expect(!app.firstSyncStore.hasLoaded("g1"))

        gate.signal()
        await refreshing.value
        #expect(app.firstSync(for: Self.inbox) == nil)
        #expect(app.firstSyncStore.hasLoaded("g1"))
        #expect(app.inboxThreads.map(\.id.thread) == ["t1"])
    }

    @Test(.timeLimit(.minutes(1)))
    func neverShowsWhenRowsWereKept() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.cached[Self.inbox] = [Fixture.row("kept")] }
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.firstSync(for: Self.inbox) == nil)
        #expect(app.firstSyncing.isEmpty)
        // Someone who already uses the app counts as loaded at once.
        #expect(app.firstSyncStore.hasLoaded("g1"))
        gate.signal()
        await refreshing.value
    }

    @Test func aFailedRefreshEndsItAndTheNextOneMarksItLoaded() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.fail("refreshMailbox", with: .Offline)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        await app.refresh(Self.inbox)
        #expect(app.firstSyncing.isEmpty)
        #expect(!app.firstSyncStore.hasLoaded("g1"))
        #expect(app.isOffline)

        await app.refresh(Self.inbox)
        #expect(app.firstSyncing.isEmpty)
        #expect(app.firstSyncStore.hasLoaded("g1"))
    }

    @Test(.timeLimit(.minutes(1)))
    func theLoadedFlagSurvivesAndIsForgottenWithTheAccount() async throws {
        let defaults = try #require(UserDefaults(suiteName: "tests.\(UUID().uuidString)"))
        let store = FirstSyncStore(defaults: defaults)
        let first = Fixture.app(FakeEngine(accounts: [Fixture.gmail]))
        first.firstSyncStore = store
        await first.reloadAccounts()
        await first.refresh(Self.inbox)
        #expect(store.hasLoaded("g1"))

        // The next launch: nothing kept (cleared, say), but listed here before.
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let (gate, started) = held(engine)
        let again = Fixture.app(engine)
        again.firstSyncStore = FirstSyncStore(defaults: defaults)
        await again.reloadAccounts()
        let refreshing = Task { await again.refresh(Self.inbox) }
        await firstStart(started)
        #expect(again.firstSync(for: Self.inbox) == nil)
        gate.signal()
        await refreshing.value

        engine.state.withLock { $0.refreshGate = nil }
        await again.removeAccount("g1")
        #expect(!store.hasLoaded("g1"))
        #expect(defaults.object(forKey: FirstSyncStore.key("g1")) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func allInboxesSaysYourMailWhileAnyAccountSyncs() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let imapInbox = ListingKey(account: "i1", mailbox: .inbox)
        engine.state.withLock { $0.cached[Self.inbox] = [Fixture.row("kept")] }
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(imapInbox) }
        await firstStart(started)
        #expect(app.firstSync(for: imapInbox) == .mail)
        #expect(app.firstSync(for: Self.inbox) == nil)
        #expect(app.firstSync(for: .allInboxes) == .mail)
        #expect(app.firstSync(for: .allInboxes)?.line == "Loading your mail for the first time…")
        gate.signal()
        await refreshing.value
        #expect(app.firstSync(for: .allInboxes) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func allInboxesComingBackEndsItAndMarksEveryAccountLoaded() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.firstSync(for: .allInboxes) == .mail)
        engine.state.withLock { $0.refreshGate = nil }
        await app.refreshAllInboxes()
        #expect(app.firstSyncing.isEmpty)
        #expect(app.firstSyncStore.hasLoaded("g1"))
        #expect(app.firstSyncStore.hasLoaded("i1"))
        gate.signal()
        await refreshing.value
    }

    // MARK: Kept listing: an inbox listed here before shows as it was kept, Inbox zero
    // included, while the network is asked (#129).

    @Test(.timeLimit(.minutes(1)))
    func anInboxListedBeforeIsInboxZeroWhileItRefreshes() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        app.firstSyncStore.markLoaded("g1")
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.listings[Self.inbox]?.isFresh == false)
        #expect(app.listings[Self.inbox]?.isListed == true)
        #expect(app.listings[Self.inbox]?.threads.isEmpty == true)
        #expect(app.firstSync(for: Self.inbox) == nil)
        gate.signal()
        await refreshing.value
        #expect(app.listings[Self.inbox]?.isFresh == true)
    }

    @Test(.timeLimit(.minutes(1)))
    func anInboxNeverListedKeepsItsLoadingRows() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.listings[Self.inbox]?.isListed == false)
        gate.signal()
        await refreshing.value
        #expect(app.listings[Self.inbox]?.isListed == true)
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefreshThatComesFirstStillShowsWhatWasKept() async {
        // The refresh of every account can reach the inbox before the launch shows it.
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.cached[Self.inbox] = [Fixture.row("kept")] }
        let (gate, started) = held(engine)
        let app = Fixture.app(engine)
        await app.reloadAccounts()

        let refreshing = Task { await app.refresh(Self.inbox) }
        await firstStart(started)
        #expect(app.listings[Self.inbox]?.threads.map(\.id.thread) == ["kept"])
        gate.signal()
        await refreshing.value
    }

    @Test func clearingKeptMailForgetsWhatWasListed() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        app.firstSyncStore.markLoaded("g1")
        await app.reloadAccounts()
        // Clearing lists the inbox again, which would mark it listed: offline, it can't.
        engine.fail("refreshMailbox", with: .Offline)
        await app.clearKeptMail()
        #expect(!app.firstSyncStore.hasLoaded("g1"))
    }

    @Test func allInboxesListedBeforeIsInboxZeroWhileTheNetworkFails() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.fail("allInboxes", with: .Offline)
        let app = Fixture.app(engine)
        app.firstSyncStore.markLoaded("g1")
        app.firstSyncStore.markLoaded("i1")
        await app.reloadAccounts()
        await app.refreshAllInboxes()
        #expect(app.allInboxesListing?.isFresh == false)
        #expect(app.allInboxesListing?.isListed == true)
    }

    @Test func allInboxesWithAnAccountNeverListedKeepsItsLoadingRows() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.fail("allInboxes", with: .Offline)
        let app = Fixture.app(engine)
        app.firstSyncStore.markLoaded("g1")
        await app.reloadAccounts()
        await app.refreshAllInboxes()
        #expect(app.allInboxesListing?.isListed == false)
    }

    @Test func theServiceWordFollowsTheAccountsKind() {
        #expect(FirstSyncService(.gmail) == .gmail)
        #expect(FirstSyncService(.microsoft) == .outlook)
        #expect(FirstSyncService(.imap) == .mail)
        #expect(FirstSyncService(.jmap) == .mail)
        #expect(FirstSyncService.outlook.line == "Loading Outlook for the first time…")
    }
}
