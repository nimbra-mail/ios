import Contacts
import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Settings › Contacts' Apple Contacts row: what it offers for each state iOS allows, its
/// switch (off forgets the cards and reads nothing, on reads them again, kept on the
/// iPhone), the picker of limited access, and Settings' Contacts row.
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
        let contacts = SystemContacts(source: source, defaults: defaults)
        contacts.attach(EngineHost(engine: engine, oauth: Fixture.oauth))
        return (contacts, engine)
    }

    private static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    // MARK: The row

    @Test(arguments: [
        (ContactsAccess.notDetermined, AppleContactsRow.Control.connect, nil, false),
        (.authorized, .toggle(isOn: true), .contacts(12), false),
        (.limited, .toggle(isOn: true), .contacts(12), true),
        (.denied, .openSettings, .offInSettings, false),
        (.restricted, .unavailable, .notAllowed, false),
    ] as [(ContactsAccess, AppleContactsRow.Control, AppleContactsRow.Status?, Bool)])
    func theRowOffersWhatEachStateAllows(access: ContactsAccess, control: AppleContactsRow.Control, status: AppleContactsRow.Status?, chooses: Bool) {
        let row = AppleContactsRow(access: access, isOn: true, kept: 12, isSyncing: false)
        #expect(row.control == control)
        #expect(row.status == status)
        #expect(row.choosesContacts == chooses)
    }

    @Test(arguments: [ContactsAccess.authorized, .limited])
    func switchedOffTheRowSaysNothingMoreAndOffersNoPicker(access: ContactsAccess) {
        let row = AppleContactsRow(access: access, isOn: false, kept: 0, isSyncing: false)
        #expect(row.control == .toggle(isOn: false))
        #expect(row.status == nil)
        #expect(!row.choosesContacts)
    }

    @Test func theFirstReadSaysSyncingUntilThereIsACount() {
        #expect(AppleContactsRow(access: .authorized, isOn: true, kept: nil, isSyncing: true).status == .syncing)
        // Switched on again: the zero from when it was off is not a count.
        #expect(AppleContactsRow(access: .authorized, isOn: true, kept: 0, isSyncing: true).status == .syncing)
        #expect(AppleContactsRow(access: .authorized, isOn: true, kept: 3, isSyncing: true).status == .contacts(3))
        #expect(AppleContactsRow(access: .authorized, isOn: true, kept: 0, isSyncing: false).status == .contacts(0))
        // A read that failed with nothing kept yet says nothing.
        #expect(AppleContactsRow(access: .authorized, isOn: true, kept: nil, isSyncing: false).status == nil)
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

    @Test func theSwitchIsKeptOnTheIPhone() async {
        let defaults = Self.defaults()
        let source = FakeContactSource(status: .authorized)
        #expect(SystemContacts(source: source, defaults: defaults).isOn)

        let (contacts, _) = Self.contacts(source, defaults: defaults)
        await contacts.setOn(false)

        #expect(defaults.object(forKey: SystemContacts.isOnKey) as? Bool == false)
        #expect(!SystemContacts(source: source, defaults: defaults).isOn)
        // Without a place to keep it (the sample mail, previews), it starts on.
        #expect(SystemContacts(source: source).isOn)
    }

    @Test func offWhileNeverAskedAsksNothing() async {
        let source = FakeContactSource(status: .notDetermined, cards: [Self.card("1", "ben@example.com")])
        let (contacts, _) = Self.contacts(source)

        await contacts.setOn(false)
        await contacts.setOn(true)

        #expect(source.requests == 0)
        #expect(source.reads == 0)
    }

    // MARK: Limited access

    @Test func closingThePickerReadsEveryCardAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .limited, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source)
        await app.start()
        await app.systemContacts.sync()
        #expect(app.systemContacts.kept == 1)

        // The picker reports only the cards added.
        source.state.withLock { $0.cards.append(Self.card("2", "cleo@example.com")) }
        await app.systemContactsPickerClosed()

        #expect(source.reads == 2)
        #expect(engine.state.withLock { $0.systemContacts.map(\.identifier) } == ["1", "2"])
        #expect(app.systemContacts.kept == 2)
        #expect(source.requests == 0)
    }

    // MARK: The app

    @Test func offTakesTheirPhotosAndPeopleAtOnce() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let photo = SamplePicture(color: 0x336699, mark: .person).png(pixels: 64)!
        engine.state.withLock { $0.keptPictures["ben@example.com"] = SenderPicture(bytes: photo, kind: .png, source: .apple) }
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source)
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

    @Test func settingsContactsRowIsOnWithAppleContactsAlone() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.contactsStatuses["g1"] = ContactsStatus(
                accountId: "g1", enabled: false, provider: .google, state: .off, contacts: 0, lastSyncedMs: nil
            )
        }
        let app = Fixture.app(engine, contacts: FakeContactSource(status: .authorized))
        await app.start()
        // Apple Contacts are read: on before the accounts' statuses are.
        #expect(app.contactsAreOn == true)

        await app.setSystemContactsOn(false)
        #expect(app.contactsAreOn == nil)
        await app.loadContactsStatuses()
        #expect(app.contactsAreOn == false)
    }

    @Test(arguments: [CNAuthorizationStatus.notDetermined, .denied, .restricted])
    func settingsContactsRowIsOffWhenAppleContactsCannotBeRead(status: CNAuthorizationStatus) async {
        let app = Fixture.app(FakeEngine(accounts: []), contacts: FakeContactSource(status: status))
        await app.start()
        #expect(app.contactsAreOn == false)
    }

    // MARK: The sample

    @Test func theSampleOffersApplesCardsInSearch() throws {
        let engine = SampleEngine()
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
