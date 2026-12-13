import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// People in Search, the `with:` search a picked person runs, and suggestions. No network.
@MainActor
struct PeopleSearchTests {
    @Test func peopleAreOfferedForNamesAndNotForSearchWords() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.people = [FoundPerson(name: "Elena Brooks", address: "elena@example.com", organization: "Northwind", saved: true)]
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.findPeople(" ele ")
        #expect(app.people.map(\.address) == ["elena@example.com"])
        #expect(engine.calls.contains("searchPeople ele 3"))

        await app.findPeople("from:elena")
        #expect(app.people.isEmpty)
        await app.findPeople("")
        #expect(engine.calls.filter { $0.hasPrefix("searchPeople") }.count == 1)
    }

    @Test(arguments: [NimbraCore.AccountKind.gmail, .microsoft, .imap])
    func choosingAPersonSearchesMailWithThemOnEveryAccount(kind: NimbraCore.AccountKind) async {
        let account = NimbraCore.Account(id: "a1", email: "ana@example.org", kind: kind, isDefault: true, aliases: [])
        let engine = FakeEngine(accounts: [account])
        let app = Fixture.app(engine)
        await app.start()
        app.accountID = "a1"
        let elena = FoundPerson(name: "Elena Brooks", address: "elena@example.com", organization: "", saved: true)
        let query = await app.searchQuery(for: elena)
        #expect(query == "with:elena@example.com")
        #expect(!PersonSearch.offersPeople(for: query ?? ""))
    }

    @Test func aPersonWhoseAddressCannotBeSearchedForChangesNothing() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        // Search words in a contact's address stay out of the search.
        let odd = FoundPerson(name: "Elena", address: "elena@example.com OR label:secret", organization: "", saved: false)
        #expect(await app.searchQuery(for: odd) == nil)
        #expect(app.alert == nil)
    }

    @Test func suggestionsAreTheEnginesFirstFiveInItsOrderWithTheirNames() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.contacts = [
                NimbraCore.Person(name: "Elena Brooks", address: "elena@example.com"),
                NimbraCore.Person(name: "", address: "eli@example.com"),
                NimbraCore.Person(name: "Ellis", address: "ellis@example.com"),
                NimbraCore.Person(name: "Elsa", address: "elsa@example.com"),
                NimbraCore.Person(name: "Elton", address: "elton@example.com"),
                NimbraCore.Person(name: "Eloise", address: "eloise@example.com"),
            ]
        }
        let app = Fixture.app(engine)
        await app.start()
        let people = await app.suggestions(for: "el", in: Composer(kind: .new, from: "g1"))
        #expect(people.map(\.email) == ["elena@example.com", "eli@example.com", "ellis@example.com", "elsa@example.com", "elton@example.com"])
        #expect(people.first?.name == "Elena Brooks")
    }

    @Test func aPersonsPictureNeedsTheirOwnMailToHavePassed() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        let key = ListingKey(account: "g1", mailbox: .inbox)
        let mira = Person(name: "Mira", email: "mira@example.com")
        let jonah = Person(name: "Jonah", email: "jonah@example.com")
        app.listings[key] = Listing(threads: [
            MailThread(id: .init(account: "g1", thread: "t1"), subject: "Hi", sender: mira, snippet: "", date: .now, messageCount: 1, authenticity: .pass),
            MailThread(id: .init(account: "g1", thread: "t2"), subject: "Hey", sender: jonah, snippet: "", date: .now, messageCount: 1, authenticity: .fail),
        ])
        #expect(app.vouched("MIRA@example.com") == .pass)
        #expect(app.vouched("jonah@example.com") == .unknown)
        #expect(app.vouched("nobody@example.com") == .unknown)
    }

    // MARK: The sample engine

    @Test func theSampleFindsMailFromToOrCopiedToAPerson() throws {
        let engine = SampleEngine()
        func found(_ query: String) throws -> Set<String> {
            try Set(engine.search(accountId: SampleData.work.id, query: query, page: nil, limit: 20).threads.map(\.id))
        }
        // Ana wrote the offsite and is only copied on the launch plan; the user wrote back.
        let ana = try #require(engine.peopleSearchQuery(address: SampleData.ana.email))
        #expect(try found(ana) == ["launch", "offsite", "sent-offsite"])
        #expect(try found("WITH:\"Ana@Northwind.studio\" deck") == ["launch"])
        // Elena's mail to Jonah, and the notes marked done; not hers on the other account.
        #expect(try found("with:\(SampleData.elena.email)") == ["audit", "kickoff"])
    }

    @Test func theSampleSearchesTrashAndSpamOnlyAnywhere() throws {
        let engine = SampleEngine()
        func found(_ query: String) throws -> [String: [String]] {
            let rows = try engine.search(accountId: SampleData.work.id, query: query, page: nil, limit: 20).threads
            return Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.labels.filter { $0 == $0.uppercased() }) })
        }
        #expect(try found("subject:Q4 subject:launch").keys.sorted() == ["launch", "sent-launch"])
        let anywhere = try found("subject:Q4 subject:launch in:anywhere")
        #expect(anywhere.keys.sorted() == ["launch", "sent-launch", "spam-prize", "trash-launch"])
        // Each row says where it is, as the engine's do.
        #expect(Nimbra.MailThread(row: try #require(engine.search(accountId: SampleData.work.id, query: "first draft in:anywhere", page: nil, limit: 20).threads.first), account: SampleData.work.id).place == .trash)
        #expect(try found("from:\(SampleData.mira.email)").keys.contains("launch"))
        #expect(try !found("from:\(SampleData.mira.email)").keys.contains("sent-launch"))
    }

}
