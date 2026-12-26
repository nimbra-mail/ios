import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Search from All inboxes: every account of the Space by itself, their results merged. No
/// network.
@MainActor
struct SearchEverywhereTests {
    @Test func allInboxesSearchesEveryAccountNewestFirst() async {
        let (app, engine) = await started()
        #expect(app.searchedAccounts == ["g1", "i1"])
        await app.find("launch")
        #expect(app.searchResults.map(\.id.thread) == ["g-new", "i-mid", "g-old"])
        #expect(app.searchResults.map(\.id.account) == ["g1", "i1", "g1"])
        #expect(Set(engine.state.withLock { $0.searched }) == ["g1", "i1"])
        #expect(!app.isFinding)
    }

    @Test func eachAccountPagesByItself() async {
        let (app, engine) = await started()
        await app.find("launch")
        #expect(app.searchNextPages == ["i1": "p2"])
        await app.findMore("launch")
        #expect(app.searchResults.map(\.id.thread) == ["g-new", "i-mid", "g-old", "i-last"])
        #expect(app.searchNextPages.isEmpty)
        // The one that had no more was not asked again.
        #expect(engine.state.withLock { $0.searched }.filter { $0.hasPrefix("g1") } == ["g1"])
    }

    @Test func anAccountThatFailsLeavesTheOthers() async {
        let (app, _) = await started { $0.unsearchable = ["g1"] }
        await app.find("launch")
        #expect(app.searchResults.map(\.id.thread) == ["i-mid"])
        #expect(!app.isFinding)
    }

    @Test func aPickedAccountNarrowsIt() async {
        let (app, engine) = await started()
        app.searchAccount = "i1"
        #expect(app.searchedAccounts == ["i1"])
        await app.find("launch")
        #expect(app.searchResults.map(\.id.account) == ["i1"])
        #expect(engine.state.withLock { $0.searched } == ["i1"])
        app.searchAccount = nil
        #expect(app.searchedAccounts == ["g1", "i1"])
    }

    @Test func anAccountShownByItselfIsSearchedAlone() async {
        let (app, _) = await started()
        app.showsEveryAccount = false
        app.accountID = "i1"
        #expect(app.searchedAccounts == ["i1"])
    }

    @Test func allAccountsCanBePickedFromOneAccount() async {
        let (app, _) = await started()
        app.showsEveryAccount = false
        app.accountID = "i1"
        app.pickSearchAccount(nil)
        #expect(app.searchedAccounts == ["g1", "i1"])
        app.pickSearchAccount("g1")
        #expect(app.searchedAccounts == ["g1"])
        // Closed: the next search starts in the account shown.
        app.forgetSearchAccount()
        #expect(app.searchedAccounts == ["i1"])
    }

    @Test func findRelatedFromAllInboxesLooksInTheThreadsAccount() async {
        let (app, _) = await started()
        app.accountID = "g1"
        app.listings[ListingKey(account: "g1", mailbox: .inbox)] = Listing(threads: [
            Nimbra.MailThread(row: Fixture.row("t1", from: "ben@example.com"), account: "g1"),
        ])
        app.findRelated(.from, of: MailThread.ID(account: "g1", thread: "t1"))
        #expect(app.searchedAccounts == ["g1"])
    }

    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.found = [
                "g1": ["": ThreadPage(threads: [Fixture.row("g-new", at: 400), Fixture.row("g-old", at: 200)], nextPage: nil)],
                "i1": [
                    "": ThreadPage(threads: [Fixture.row("i-mid", at: 300)], nextPage: "p2"),
                    "p2": ThreadPage(threads: [Fixture.row("i-last", at: 100)], nextPage: nil),
                ],
            ]
            setUp(&state)
        }
        let app = Fixture.app(engine)
        await app.start()
        app.showsEveryAccount = true
        return (app, engine)
    }
}
