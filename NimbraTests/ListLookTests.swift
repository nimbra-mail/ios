import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The list's look (Settings › Appearance), as on the Mac: each row of a list of several
/// accounts names its account, in its colour.
@MainActor
struct ListLookTests {
    private func app(_ accounts: [NimbraCore.Account]) async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: accounts))
        await app.start()
        return app
    }

    @Test func aMixedListNamesItsAccountsByDefault() {
        #expect(ListLook.accountNamesByDefault)
    }

    @Test func anAccountsChosenColourMarksItsRows() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        await app.setAccountColor("i1", "#16a766")
        #expect(app.accountStripe("i1") == "#16a766")
    }

    @Test func theFirstAccountsWithoutAColourTakeOnesEasyToTellApart() async {
        let ids = (1...5).map { "a\($0)" }
        let app = await app(ids.map { id in
            NimbraCore.Account(id: id, email: "\(id)@example.org", kind: .imap, isDefault: id == "a1", aliases: [])
        })
        // Blue, orange, green, purple, teal: never red first.
        #expect(ids.map { app.accountStripe($0) } == ["#4a86e8", "#ffad47", "#16a766", "#a479e2", "#2da2bb"])
    }

    @Test func theAutomaticColoursAreTheEnginesPaletteEachOnce() {
        #expect(AppModel.automaticAccountColors.sorted() == AppModel.palette.map(\.hex).sorted())
        #expect(Set(AppModel.automaticAccountColors).count == AppModel.automaticAccountColors.count)
    }

    @Test func oneAccountHasNoRowsToTellApart() async {
        let app = await app([Fixture.gmail])
        #expect(app.accountStripe("g1") == nil)
    }

    @Test func anAccountNoLongerThereHasNoColour() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        #expect(app.accountStripe("gone") == nil)
    }

    // The rule itself, as the Mac's `stripe_hex` tests have it.

    private let palette = ["#aa0000", "#00bb00", "#0000cc"]

    @Test func aColourAnotherAccountChoseIsSkipped() {
        let chosen: [String?] = ["#00BB00", nil]
        #expect(AppModel.stripe(chosen: chosen, index: 0, palette: palette) == "#00BB00")
        #expect(AppModel.stripe(chosen: chosen, index: 1, palette: palette) == "#aa0000")
    }

    @Test func accountsWithoutAColourTakeTheFreeOnesInTurn() {
        let chosen: [String?] = [nil, "#aa0000", nil, nil]
        #expect(AppModel.stripe(chosen: chosen, index: 0, palette: palette) == "#00bb00")
        #expect(AppModel.stripe(chosen: chosen, index: 2, palette: palette) == "#0000cc")
        #expect(AppModel.stripe(chosen: chosen, index: 3, palette: palette) == "#00bb00")
    }

    @Test func aColourThatIsNotHexCountsAsNone() {
        let chosen: [String?] = ["red", nil]
        #expect(AppModel.stripe(chosen: chosen, index: 0, palette: palette) == "#aa0000")
        #expect(AppModel.stripe(chosen: chosen, index: 1, palette: palette) == "#00bb00")
    }

    @Test func withEveryColourChosenThePaletteGoesRoundAgain() {
        let chosen: [String?] = ["#aa0000", "#00bb00", "#0000cc", nil]
        #expect(AppModel.stripe(chosen: chosen, index: 3, palette: palette) == "#aa0000")
    }
}
