import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Search's filters, its recent searches, and what it says when it could not ask. No network.
@MainActor
struct SearchFiltersTests {
    private static let ana = SearchFilters.Who.from("ana@example.com", name: "Ana Lima")

    @Test func filtersAskWithTheSearchWordsTheyStandFor() {
        let filters = SearchFilters(who: Self.ana, age: .month, hasFile: true, isUnread: true, anywhere: true)
        #expect(filters.query("invoice") == "invoice from:ana@example.com newer_than:30d has:attachment is:unread in:anywhere")
        #expect(SearchFilters(hasFile: true).query("") == "has:attachment")
        #expect(SearchFilters().query("invoice") == "invoice")
        // A name of several words stays one value.
        #expect(SearchFilters(who: .from("Ana Lima")).query("") == "from:\"Ana Lima\"")
        // A phrase still open does not take in what is added.
        #expect(SearchFilters(isUnread: true).query("\"project plan") == "\"project plan\" is:unread")
        #expect(SearchFilters(isUnread: true).query("\"project plan\"") == "\"project plan\" is:unread")
        #expect(SearchFilters(isUnread: true).query("5\" screen") == "5\" screen is:unread")
    }

    @Test func aFilterAloneAsksTheServerAndOneLetterDoesNot() async {
        let (app, engine) = await started()
        await app.find("l")
        #expect(engine.state.withLock { $0.searched }.isEmpty)
        await app.find("", filters: SearchFilters(anywhere: true))
        #expect(engine.state.withLock { $0.searched }.isEmpty)
        await app.find("", filters: SearchFilters(isUnread: true))
        #expect(engine.calls.contains("search is:unread"))
        await app.find("from:")
        #expect(!engine.calls.contains("search from:"))
    }

    @Test func theDevicesMatchesPassTheFilters() async {
        let (app, _) = await started()
        var read = MailThread(row: Fixture.row("read", from: "ana@example.com"), account: "g1")
        read.isUnread = false
        read.hasAttachments = true
        var unread = MailThread(row: Fixture.row("unread", from: "ben@example.com"), account: "g1")
        unread.isUnread = true
        unread.hasAttachments = false
        app.listings[ListingKey(account: "g1", mailbox: .inbox)] = Listing(threads: [read, unread])
        func found(_ filters: SearchFilters) -> Set<String> {
            Set(app.localMatches("", in: "g1", filters: filters).map(\.id.thread))
        }
        #expect(found(SearchFilters(isUnread: true)) == ["unread"])
        #expect(found(SearchFilters(hasFile: true)) == ["read"])
        #expect(found(SearchFilters(who: Self.ana)) == ["read"])
        #expect(found(SearchFilters()).isEmpty)
        read.date = .now.addingTimeInterval(-10 * 86_400)
        #expect(!SearchFilters(age: .week).allows(read))
        #expect(SearchFilters(age: .month).allows(read))
    }

    @Test func anAccountThatCouldNotBeAskedIsSaid() async {
        let (app, engine) = await started { $0.unsearchable = ["g1"] }
        await app.find("launch")
        #expect(app.searchFailed == ["g1"])
        engine.state.withLock { $0.unsearchable = [] }
        await app.find("launch")
        #expect(app.searchFailed.isEmpty)
    }

    @Test func aSearchWordWithoutItsValueAwaitsIt() {
        #expect(SearchWords.awaitsValue("from:"))
        #expect(SearchWords.awaitsValue("invoice From: "))
        #expect(!SearchWords.awaitsValue("from:ana"))
        #expect(!SearchWords.awaitsValue("is:unread "))
        #expect(!SearchWords.awaitsValue(""))
    }

    @Test func recentSearchesAreTheLastFiveOnceEachAndKept() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/recent.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let (app, _) = await started()
        app.recentSearchStore = KeptList(file: file)
        for words in ["one", "two", "three", "four", "five", "six", "THREE "] { app.keepSearch(RecentSearch(words: words)) }
        app.keepSearch(RecentSearch(words: "  "))
        #expect(app.recentSearches.map(\.words) == ["THREE", "six", "five", "four", "two"])
        // The same words with a filter are another search.
        app.keepSearch(RecentSearch(words: "six", filters: SearchFilters(who: Self.ana)))
        #expect(app.recentSearches.count == 5)

        let (again, _) = await started()
        again.recentSearchStore = KeptList(file: file)
        again.loadRecentSearches()
        #expect(again.recentSearches == app.recentSearches)
        #expect(again.recentSearches.first?.filters.who == Self.ana)

        app.forgetSearch(app.recentSearches[0])
        #expect(app.recentSearches.count == 4)
        app.forgetRecentSearches()
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func recentSearchesStayWhereTheyWereMade() async {
        let (app, _) = await started()
        app.pickSearchAccount("g1")
        app.keepSearch(RecentSearch(words: "launch"))
        #expect(app.shownRecentSearches.map(\.words) == ["launch"])
        app.pickSearchAccount("i1")
        #expect(app.shownRecentSearches.isEmpty)
        app.pickSearchAccount(nil)
        #expect(app.shownRecentSearches.map(\.words) == ["launch"])
    }

    @Test func trashAndSpamStayOutUntilAskedFor() async {
        let (app, _) = await started()
        app.listings[ListingKey(account: "g1", mailbox: .spam)] = Listing(threads: [
            MailThread(row: Fixture.row("spam", unread: true, labels: []), account: "g1"),
        ])
        #expect(app.localMatches("", in: "g1", filters: SearchFilters(isUnread: true)).isEmpty)
        #expect(app.localMatches("", in: "g1", filters: SearchFilters(isUnread: true, anywhere: true)).count == 1)
    }

    @Test func mailFoundInTrashIsRestoredFromThere() async {
        let (app, engine) = await started()
        let found = MailThread(row: Fixture.row("t1", labels: ["TRASH"]), account: "g1")
        app.searchResults = [found]
        #expect(app.source(of: found.id) == .trash)
        await app.moveToInbox(found.id)
        #expect(app.searchResults.first?.place == .inbox)
        #expect(!engine.calls.isEmpty)
    }

    @Test func recentSearchesGoWithTheMail() async {
        let (app, _) = await started()
        app.keepSearch(RecentSearch(words: "launch"))
        await app.clearKeptMail()
        #expect(app.recentSearches.isEmpty)
        app.keepSearch(RecentSearch(words: "launch"))
        await app.removeAccount("i1")
        #expect(app.recentSearches.isEmpty)
    }

    @Test func familiarPeopleAreThoseTheEngineKnowsMostMailFirst() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.people = ["ana", "ben"].map { FoundPerson(name: $0, address: "\($0)@example.com", organization: "", saved: false) } }
        app.listings[ListingKey(account: "g1", mailbox: .inbox)] = Listing(threads: [
            MailThread(row: Fixture.row("1", from: "ana@example.com"), account: "g1"),
            MailThread(row: Fixture.row("2", from: "ben@example.com"), account: "g1"),
            MailThread(row: Fixture.row("3", from: "Ben@example.com"), account: "g1"),
            MailThread(row: Fixture.row("4", from: "no-reply@example.com"), account: "g1"),
        ])
        #expect(await app.familiarPeople(in: ["g1"]).map(\.address) == ["ben@example.com", "ana@example.com"])
        #expect(await app.familiarPeople(in: ["i1"]).isEmpty)
    }

    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { setUp(&$0) }
        let app = Fixture.app(engine)
        await app.start()
        app.showsEveryAccount = true
        return (app, engine)
    }
}
