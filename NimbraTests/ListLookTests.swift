import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The list's look (Settings › Appearance), as on the Mac: unread mail standing out, and
/// each row of a list of several accounts marked with its account's colour.
@MainActor
struct ListLookTests {
    private func app(_ accounts: [NimbraCore.Account]) async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: accounts))
        await app.start()
        return app
    }

    @Test func theCalmListIsTheDefault() {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        #expect(!defaults.bool(forKey: ListLook.unreadStandsOutKey))
        #expect(!defaults.bool(forKey: ListLook.accountColorsKey))
    }

    @Test func anAccountsChosenColourMarksItsRows() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        await app.setAccountColor("i1", "#16a766")
        #expect(app.accountStripe("i1") == "#16a766")
    }

    @Test func withoutAColourARowTakesThePalettesColourOfItsAccountsPlace() async {
        let app = await app([Fixture.gmail, Fixture.imap, Fixture.microsoft])
        let palette = AppModel.palette.map(\.hex)
        #expect(app.accountStripe("g1") == palette[0])
        #expect(app.accountStripe("i1") == palette[1])
        #expect(app.accountStripe("o1") == palette[2])
    }

    @Test func oneAccountHasNoRowsToTellApart() async {
        let app = await app([Fixture.gmail])
        #expect(app.accountStripe("g1") == nil)
    }

    @Test func anAccountNoLongerThereHasNoColour() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        #expect(app.accountStripe("gone") == nil)
    }
}
