import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The colours picked behind people's initials.
@MainActor
struct AvatarColorsTests {
    @Test func aColourIsReadOnceForAnAddressInAnyCase() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.avatarColors["ana@x.test"] = "#4a86e8" }
        let app = Fixture.app(engine)
        await app.start()
        app.avatarColors.show("Ana@x.test")
        app.avatarColors.show("ana@x.test ")
        app.avatarColors.show("no address")
        await app.avatarColors.settled()
        #expect(engine.state.withLock { $0.avatarColorsAsked } == ["ana@x.test"])
        #expect(app.avatarColors.of("ANA@x.test") == "#4a86e8")
        // A backup brought other colours: read again.
        engine.state.withLock { $0.avatarColors = [:] }
        app.avatarColors.readAgain()
        await app.avatarColors.settled()
        #expect(app.avatarColors.of("ana@x.test") == nil)
    }

    @Test func aColourPickedShowsAtOnceAndGoesBackWhenRefused() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        await app.setAvatarColor("ana@x.test", "#4a86e8")
        #expect(app.avatarColors.of("ana@x.test") == "#4a86e8")
        #expect(engine.state.withLock { $0.avatarColors } == ["ana@x.test": "#4a86e8"])
        engine.fail("setAvatarColor", with: .Invalid(message: "No."))
        await app.setAvatarColor("ana@x.test", nil)
        #expect(app.avatarColors.of("ana@x.test") == "#4a86e8")
        #expect(app.alert == .invalid("No."))
    }

    @Test func theUsersAliasesWearTheirAccountsColourOnlyOnVouchedMail() {
        let own = [["ana@gmail.com", "hello@ana.test"], ["ana@example.org"]]
        #expect(AvatarColors.address("Hello@ana.test", vouched: true, own: own) == "ana@gmail.com")
        #expect(AvatarColors.address("Hello@ana.test", vouched: false, own: own) == "Hello@ana.test")
        #expect(AvatarColors.address("ben@x.test", vouched: true, own: own) == "ben@x.test")
    }

    @Test func aPickedColoursGradientRunsFromAPaleTintToADeeperOne() throws {
        let grey = try #require(Tone.stops(picked: "#808080"))
        #expect(grey.top == 0xB3B3B3)
        // Deeper; a grey, whose hue is 0, turns a little warm, as on the Mac.
        #expect(grey.bottom == 0x7B5252)
        let blue = try #require(Tone.stops(picked: "#4a86e8"))
        #expect(blue.top == 0x92B6F1)
        // Deeper, and still a blue.
        #expect(blue.bottom & 0xFF > (blue.bottom >> 8) & 0xFF)
        #expect((blue.bottom >> 8) & 0xFF > blue.bottom >> 16)
        #expect(Tone.stops(picked: "blue") == nil)
        #expect(Tone.stops(picked: "#12345") == nil)
    }
}
