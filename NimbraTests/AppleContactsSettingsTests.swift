import Contacts
import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Settings › Privacy & Security's Apple Contacts, as on the Mac: off until turned on (the
/// only time iOS is asked), what keeps it from working with the way to fix it, its switch
/// (off forgets the cards, on reads them again, kept on the iPhone), and Clear and the
/// last sign-out turning it off.
@MainActor
struct AppleContactsSettingsTests {
    private static func card(_ identifier: String, _ address: String) -> SystemContact {
        SystemContact(
            identifier: identifier, name: "Person \(identifier)", given: "Person", family: identifier, nickname: "", organization: "",
            emails: [ContactEmail(address: address, label: "Work")], thumbnail: nil, isMe: false
        )
    }

    private static func contacts(
        _ source: FakeContactSource, defaults: UserDefaults? = nil
    ) -> (contacts: SystemContacts, engine: FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let contacts = SystemContacts(source: source, defaults: defaults, isOn: defaults == nil ? true : nil)
        contacts.attach(EngineHost(engine: engine, oauth: Fixture.oauth))
        return (contacts, engine)
    }

    private static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    // MARK: The switch

    @Test func offForgetsTheCardsAndReadsNothingMore() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        await contacts.sync()
        #expect(engine.state.withLock { $0.systemContacts.count } == 1)

        await contacts.setOn(false)
        #expect(!contacts.isOn)
        #expect(!contacts.isReading)
        #expect(engine.state.withLock { $0.systemContacts }.isEmpty)
        #expect(contacts.kept == 0)

        // The app coming back to the front reads nothing.
        await contacts.sync()
        #expect(source.reads == 1)
        #expect(engine.calls == ["setSystemContacts 1", "clearSystemContacts"])
    }

    @Test func onReadsTheCardsAgain() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        await contacts.setOn(false)
        source.state.withLock { $0.cards.append(Self.card("2", "cleo@example.com")) }

        await contacts.setOn(true)

        #expect(contacts.isReading)
        #expect(source.reads == 1)
        #expect(engine.calls == ["clearSystemContacts", "setSystemContacts 2"])
        #expect(contacts.kept == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func switchedOffDuringAReadKeepsNothingOfIt() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (started, starting) = AsyncStream.makeStream(of: Int.self)
        source.state.withLock { $0.readStarted = starting }
        source.hold()
        let (contacts, engine) = Self.contacts(source)

        let reading = Task { await contacts.sync() }
        var reads = started.makeAsyncIterator()
        _ = await reads.next()
        let switching = Task { await contacts.setOn(false) }
        #expect(await eventually { !contacts.isOn })
        source.release()
        await reading.value
        await switching.value

        #expect(source.reads == 1)
        #expect(engine.calls == ["clearSystemContacts"])
    }

    @Test func itIsOffUntilTurnedOnAndTheSwitchIsKeptOnTheIPhone() async {
        let defaults = Self.defaults()
        let source = FakeContactSource(status: .authorized)
        #expect(!SystemContacts(source: source, defaults: defaults).isOn)
        #expect(!SystemContacts(source: source).isOn)

        let (contacts, _) = Self.contacts(source, defaults: defaults)
        await contacts.setOn(true)
        #expect(defaults.object(forKey: SystemContacts.isOnKey) as? Bool == true)
        #expect(SystemContacts(source: source, defaults: defaults).isOn)

        await contacts.setOn(false)
        #expect(!SystemContacts(source: source, defaults: defaults).isOn)
    }

    @Test func whileOffTheLaunchReadsAndWritesNothing() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source)
        await app.start()

        await app.keepSystemContactsCurrent()

        #expect(source.reads == 0)
        #expect(source.requests == 0)
        #expect(!engine.calls.contains { $0.contains("SystemContacts") })
    }

    // MARK: Problems

    @Test func deniedSaysSoAndCanOnlyBeTurnedOff() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        await contacts.sync()
        #expect(contacts.problem == nil)

        // Taken away in iOS Settings: the cards go, the switch can still go off.
        source.set(.denied)
        await contacts.sync()
        #expect(contacts.problem == .notAllowed)
        #expect(!contacts.canTurnOn)
        #expect(engine.state.withLock { $0.systemContacts }.isEmpty)
        await contacts.setOn(false)
        #expect(!contacts.isOn)
        await contacts.setOn(true)
        #expect(!contacts.isOn)
        #expect(source.requests == 0)
    }

    @Test func restrictedIsNotAvailable() {
        let contacts = SystemContacts(source: FakeContactSource(status: .restricted))
        #expect(contacts.problem == .unavailable)
        #expect(!contacts.canTurnOn)
    }

    @Test func aReadThatFailedOffersTryAgain() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        source.state.withLock { $0.failsReading = true }
        let (contacts, engine) = Self.contacts(source)

        await contacts.sync()
        #expect(contacts.problem == .readFailed)
        #expect(!engine.calls.contains("setSystemContacts 1"))

        source.state.withLock { $0.failsReading = false }
        await contacts.retry()
        #expect(contacts.problem == nil)
        #expect(contacts.kept == 1)
    }

    // MARK: Limited access

    @Test func limitedAccessOffersTheChoiceAndReadsEveryCardAgainWhenItCloses() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .limited, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()
        await app.systemContacts.sync()
        #expect(app.systemContacts.choosesContacts)
        #expect(app.systemContacts.kept == 1)

        // The picker reports only the cards added.
        source.state.withLock { $0.cards.append(Self.card("2", "cleo@example.com")) }
        await app.systemContactsPickerClosed()

        #expect(source.reads == 2)
        #expect(engine.state.withLock { $0.systemContacts.map(\.identifier) } == ["1", "2"])
        #expect(source.requests == 0)

        await app.setSystemContactsOn(false)
        #expect(!app.systemContacts.choosesContacts)
    }

    // MARK: The app

    @Test func offTakesTheirPhotosAndPeopleAtOnce() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let photo = SamplePicture(color: 0x336699, mark: .person).png(pixels: 64)!
        engine.state.withLock { $0.keptPictures["ben@example.com"] = SenderPicture(bytes: photo, kind: .png, source: .apple) }
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()
        await app.systemContacts.sync()
        let slot = SenderPictureSlot()
        app.pictures.show(SenderPictureKey(address: "ben@example.com", authenticity: .unknown, pixels: 64), in: slot)
        await app.pictures.settled()
        #expect(slot.image != nil)
        app.people = [FoundPerson(name: "Person 1", address: "ben@example.com", organization: "", saved: true)]

        // The engine has no photo for Ben once his card is forgotten.
        engine.state.withLock { $0.keptPictures = [:] }
        await app.setSystemContactsOn(false)

        #expect(slot.image == nil)
        #expect(app.people.isEmpty)
        #expect(engine.calls.contains("clearSystemContacts"))
        await app.pictures.settled()
        #expect(slot.image == nil)
    }

    @Test func clearingKeptMailForgetsTheCardsAndTurnsItOff() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()
        await app.systemContacts.sync()
        #expect(app.appleContactsAreOn)

        await app.clearKeptMail()

        #expect(!app.systemContacts.isOn)
        #expect(!app.appleContactsAreOn)
        #expect(engine.state.withLock { $0.systemContacts }.isEmpty)
    }

    @Test func signingOutOfTheLastAccountTurnsItOff() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()
        await app.systemContacts.sync()

        await app.removeAccount("g1")

        #expect(app.phase == .welcome)
        #expect(!app.systemContacts.isOn)
        #expect(engine.calls.contains("clearSystemContacts"))
    }

    // MARK: The sample

    @Test func theSampleOffersApplesCardsInSearch() throws {
        let engine = SampleEngine()
        _ = try engine.setSystemContacts(contacts: SampleData.systemContacts(myAddresses: [SampleData.work.email]))
        let ana = engine.searchPeople(query: "ana", limit: 4).first { $0.address == SampleData.ana.email }
        #expect(ana?.saved == true)
        #expect(ana?.organization == "Northwind Studio")
        let everyone = engine.searchPeople(query: "northwind", limit: 50).map(\.address)
        #expect(everyone.count == Set(everyone).count)
        // The user's own card is not offered.
        #expect(engine.searchPeople(query: "luan", limit: 50).isEmpty)

        try engine.clearSystemContacts()
        #expect(engine.searchPeople(query: "ana", limit: 4).first { $0.address == SampleData.ana.email }?.saved == false)
    }
}
