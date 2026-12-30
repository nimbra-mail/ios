import NimbraCore
import Testing
@testable import Nimbra

/// Accounts signed out: a mailbox with nothing to show until they are signed in to lists
/// them, instead of loading for ever.
@MainActor
struct SignedOutInboxTests {
    @Test func anInboxWhoseAccountIsSignedOutListsItInsteadOfLoading() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.fail("refreshMailbox", with: .SignedOut(accountId: "i1"), times: 100)
        let app = Fixture.app(engine)
        await app.start()
        #expect(app.inboxListing?.isListed != true)
        #expect(app.inboxAccountsToSignIn.map(\.id) == ["i1"])

        engine.state.withLock { state in
            state.failures = [:]
            state.fresh[ListingKey(account: "i1", mailbox: .inbox)] = ThreadPage(threads: [Fixture.row("t1")], nextPage: nil)
        }
        #expect(await app.updateImapPassword("i1", password: "abcd efgh ijkl mnop") == nil)
        #expect(app.inboxAccountsToSignIn.isEmpty)
        #expect(app.inboxThreads.map(\.id.thread) == ["t1"])
    }

    @Test func mailToShowKeepsItsPlace() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("t1")] }
        engine.fail("refreshMailbox", with: .SignedOut(accountId: "i1"), times: 100)
        let app = Fixture.app(engine)
        await app.start()
        #expect(app.inboxThreads.count == 1)
        #expect(app.inboxAccountsToSignIn.isEmpty)
        // The card over the mail names the account instead.
        #expect(app.signedOutAccounts(in: app.inboxKey).map(\.id) == ["i1"])
    }

    @Test func theInboxOfEveryAccountListsThemUntilTheLastOrUntilOpened() async {
        let app = await merged()
        app.signedOut = ["g1", "i1", "o1"]
        #expect(app.inboxAccountsToSignIn.map(\.id) == ["g1", "i1", "o1"])
        #expect(!app.canOpenInbox)

        // The first is signed in to from the list, which stays for the others.
        app.reconnecting = app.inboxAccountsToSignIn.map(\.id)
        app.signedOut.remove("i1")
        #expect(app.inboxAccountsToSignIn.map(\.id) == ["g1", "i1", "o1"])
        #expect(app.canOpenInbox)

        // Opened without waiting: the mail, and the card for the others.
        app.reconnecting = []
        #expect(app.inboxAccountsToSignIn.isEmpty)
        #expect(app.signedOutAccounts(in: app.inboxKey).map(\.id) == ["g1", "o1"])

        // The last one done closes the list for good.
        app.reconnecting = ["g1", "o1"]
        app.signedOut = []
        #expect(app.reconnecting.isEmpty)
        app.signedOut = ["g1"]
        #expect(app.inboxAccountsToSignIn.isEmpty)
    }

    @Test func anAccountsOwnMailboxNamesItFirstThenTheOthers() async {
        let app = await merged()
        app.signedOut = ["g1", "i1"]
        let own = ListingKey(account: "i1", mailbox: .sent)
        #expect(app.accountsToSignIn(for: own).map(\.id) == ["i1", "g1"])
        // One that is signed in to loads as ever.
        #expect(app.accountsToSignIn(for: ListingKey(account: "o1", mailbox: .sent)).isEmpty)
        // Not every account is signed out, so the inbox can still bring mail.
        #expect(app.accountsToSignIn(for: app.inboxKey).isEmpty)
        #expect(app.accountsToSignIn(for: nil).isEmpty)
    }

    @Test func anotherAccountShownLeavesTheList() async {
        let app = await merged()
        app.signedOut = ["g1", "i1"]
        app.reconnecting = ["g1", "i1"]
        await app.selectAccount("o1")
        #expect(app.reconnecting.isEmpty)
        // The account shown already, picked again, leaves it too.
        app.reconnecting = ["g1", "i1"]
        await app.selectAccount("o1")
        #expect(app.reconnecting.isEmpty)
    }

    /// Three accounts, their inboxes merged, nothing listed yet.
    private func merged() async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft]))
        app.inboxMergesAccounts = true
        await app.start()
        app.listings = [:]
        return app
    }
}
