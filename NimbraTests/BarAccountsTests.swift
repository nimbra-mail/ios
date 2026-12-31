import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The bar's round button choosing an account, and the Inbox and Mailboxes following it.
@MainActor
struct BarAccountsTests {
    private func app(_ accounts: [NimbraCore.Account] = [Fixture.gmail, Fixture.imap]) async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: accounts))
        // The iPhone's layout.
        app.inboxFollowsMailboxes = true
        await app.start()
        return app
    }

    private func bar(stops: Int, stop: Int = 0, spaces: Int = 2) -> PhoneTabBar {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: Array(repeating: 60, count: spaces), current: 0, stops: stops, stop: stop))
        return bar
    }

    // MARK: The account shown

    @Test func theInboxAndMailboxesShowTheSameAccount() async {
        let app = await app()
        #expect(app.accountStops == [nil, "g1", "i1"])
        #expect(app.showsEveryAccount)
        #expect(app.inboxKey == .allInboxes)

        app.showAccount("i1")
        #expect(!app.showsEveryAccount)
        #expect(app.accountStop == 2)
        #expect(app.inboxKey == ListingKey(account: "i1", mailbox: .inbox))

        app.showAccount(nil)
        #expect(app.accountStop == 0)
        #expect(app.inboxKey == .allInboxes)
    }

    @Test func oneAccountHasNothingToGoBetween() async {
        let app = await app([Fixture.gmail])
        #expect(app.accountStops == ["g1"])
        app.showAccount(nil)
        #expect(!app.showsEveryAccount)
        #expect(app.accountStop == 0)
    }

    @Test func anAccountPickedLeavesTheListToSignInTo() async {
        let app = await app()
        for stop in ["i1", "i1", nil] {
            app.signedOut = ["g1"]
            app.reconnecting = ["g1", "i1"]
            app.showAccount(stop)
            #expect(app.reconnecting.isEmpty)
        }
    }

    @Test func theOneAccountLeftShowsItsOwnMailboxes() async {
        let app = await app()
        #expect(app.showsEveryAccount)
        await app.removeAccount("i1")
        #expect(app.accountStops == ["g1"])
        #expect(!app.showsEveryAccount)
    }

    @Test func theAccountPickedStaysAsTheLayoutChanges() async {
        let app = await app()
        app.inboxMergesAccounts = true
        app.showAccount("i1")
        app.inboxFollowsMailboxes = false
        #expect(!app.isInboxMerged)
        #expect(app.inboxKey == ListingKey(account: "i1", mailbox: .inbox))
    }

    @Test func eachSpaceComesBackOnItsAccount() async throws {
        let app = await app([Fixture.gmail, Fixture.imap, Fixture.microsoft])
        await app.addSpace(name: "Work", icon: "briefcase", color: nil, moving: ["o1"], shows: false)
        let personal = app.activeSpace
        let work = try #require(app.spaces.first { $0.name == "Work" }?.id)
        app.showAccount("i1")
        await app.switchSpace(work)
        #expect(app.accountStops == ["o1"])
        // Another Space's account is not one to show.
        app.showAccount("g1")
        #expect(app.accountID == "o1")
        await app.switchSpace(personal)
        #expect(app.accountStop == 2)
        #expect(app.inboxKey == ListingKey(account: "i1", mailbox: .inbox))
    }

    @Test func theLaunchShowsEveryAccountAsTheInboxDid() async {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, Fixture.imap]))
        let store = PlaceStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        store.place = PlaceStore.Place(account: "i1", split: nil, allInboxes: false)
        app.placeStore = store
        app.inboxFollowsMailboxes = true
        await app.start()
        #expect(app.accountStop == 0)
    }

    // MARK: The column

    @Test func holdingTheButtonBringsTheAccountsUp() {
        let bar = bar(stops: 3, stop: 1)
        bar.rise()
        #expect(bar.isChoosing)
        #expect(!bar.isOpen)
        #expect(bar.marked == 1)
        // Lifted where it was: they stay, to be tapped.
        #expect(bar.dragEnded(velocity: 0) == nil)
        #expect(bar.isChoosing)
        bar.choose(2)
        #expect(!bar.isChoosing)
        #expect(bar.content.stop == 2)
    }

    @Test func aFingerGoingUpPicksTheAccountItLiftsOn() {
        let bar = bar(stops: 3)
        bar.dragged(x: 261, y: 20, upright: true)
        #expect(bar.isChoosing)
        #expect(bar.marked == 0)
        bar.dragged(x: 261, y: -20, upright: true)
        #expect(bar.marked == 1)
        bar.dragged(x: 261, y: -70, upright: true)
        #expect(bar.dragEnded(velocity: 0) == .stop(2))
    }

    @Test func onTheLeftTheColumnRisesFromTheButtonToo() {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: [60, 60], current: 0, stops: 3, side: .left))
        let button: CGFloat = 31
        bar.dragged(x: button, y: 20, upright: true)
        #expect(bar.marked == 0)
        bar.dragged(x: button, y: -70, upright: true)
        #expect(bar.marked == 2)
        // Far to the right, away from it.
        bar.dragged(x: 260, y: -70, upright: true)
        #expect(bar.dragEnded(velocity: 0) == .cancel)
    }

    @Test func aFingerThatWentAwayPicksNothing() {
        let bar = bar(stops: 3)
        bar.rise()
        bar.dragged(x: 0, y: -20)
        #expect(bar.marked == nil)
        #expect(bar.dragEnded(velocity: 0) == .cancel)
        bar.fold()
        #expect(!bar.isChoosing)
        #expect(bar.content.stop == 0)
    }

    @Test func aHeldFingerGoingAlongKeepsTheAccounts() {
        let bar = bar(stops: 3)
        bar.rise()
        bar.dragged(x: 250, y: 31)
        #expect(!bar.isOpen)
        #expect(bar.isChoosing)
    }

    @Test func theRowsFitUnderTheTopOfTheScreen() {
        let few = AccountColumn(stops: 4, name: 100, container: 362, above: 600)
        #expect(few.rowHeight == AccountColumn.tallestRow)
        #expect(few.stop(inside: 31, y: 61) == 0)
        #expect(few.stop(inside: 31, y: -10) == 1)
        #expect(few.stop(inside: 31, y: -140) == 3)
        #expect(few.stop(inside: 31, y: -240) == nil)
        #expect(few.stop(inside: few.width + 60, y: 0) == nil)
        let many = AccountColumn(stops: 15, name: 900, container: 362, above: 600)
        #expect(many.height <= 600 + TabBarGeometry.height)
        #expect(many.width == 362)
    }

    @Test func voiceOverGoesRound() {
        let bar = bar(stops: 3)
        #expect(bar.step(by: -1) == 2)
        #expect(bar.step(by: 1) == 0)
        #expect(bar.step(by: 1) == 1)
    }

    @Test func itShowsOnceThatItCanBeHeld() {
        #expect(!bar(stops: 1).hint())
        let bar = bar(stops: 3)
        #expect(bar.hint())
        #expect(bar.isHinting)
        #expect(!bar.hint())
        // A finger takes over.
        bar.rise()
        #expect(!bar.isHinting)
        #expect(!bar.isLifted)
        #expect(!bar.hint())
        // So does the open row.
        bar.lower()
        #expect(bar.hint())
        bar.open()
        #expect(!bar.isHinting)
    }

    @Test func openingTheSpacesLowersTheAccounts() {
        let bar = bar(stops: 3)
        bar.rise()
        bar.open()
        #expect(!bar.isChoosing)
        // And they don't rise over the row.
        bar.rise()
        #expect(!bar.isChoosing)
    }

    @Test func withOneAccountThereIsNothingToHold() {
        let bar = bar(stops: 1)
        bar.rise()
        #expect(!bar.isChoosing)
    }

    @Test func aFingerGoingAlongStillOpensTheSpaces() {
        let bar = bar(stops: 3)
        bar.dragged(x: 261, y: 31)
        #expect(bar.isOpen)
        #expect(bar.slide != nil)
    }

    @Test func withOneAccountAFingerGoingUpOpensTheSpaces() {
        let bar = bar(stops: 1)
        bar.dragged(x: 261, y: 31, upright: true)
        #expect(bar.isOpen)
    }

    // MARK: The accounts in the open row

    @Test func theSpaceShownTappedAgainBringsItsAccountsUp() {
        let bar = bar(stops: 6, spaces: 3)
        bar.open()
        // The Spaces alone first.
        #expect(bar.storey == 0)
        let places = bar.row.items
        bar.unfold()
        #expect(bar.storey == 6 * AccountStorey.rowHeight + AccountStorey.inset + AccountStorey.gap)
        // Over the row, which stays as it is.
        #expect(bar.row.items == places)
        bar.unfold()
        #expect(bar.storey == 0)
        bar.unfold()
        // Another Space: the row alone again.
        bar.pick(1)
        #expect(bar.storey == 0)
    }

    @Test func thePanelStaysUntilOneIsPicked() async throws {
        let bar = bar(stops: 4)
        bar.open()
        bar.foldSoon()
        bar.unfold()
        try await Task.sleep(for: .seconds(1))
        #expect(bar.isOpen && bar.showsPanel)
        bar.pickStop(3)
        for _ in 0..<50 where bar.isOpen { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!bar.isOpen)
        #expect(bar.storey == 0)
        // Opened again: the row alone.
        bar.open()
        #expect(!bar.showsPanel)
    }

    @Test func oneAccountHasNoPanel() {
        let bar = bar(stops: 1)
        bar.open()
        bar.unfold()
        #expect(!bar.showsPanel)
    }

    @Test func manyAccountsScrollInTheRoomThereIs() {
        #expect(AccountStorey.height(rows: 21, above: 600) == AccountStorey.mostRows * AccountStorey.rowHeight + AccountStorey.inset + AccountStorey.gap)
        #expect(AccountStorey.scrolls(rows: 21, above: 600))
        #expect(!AccountStorey.scrolls(rows: 6, above: 600))
        #expect(AccountStorey.height(rows: 21, above: 200) == 200)
    }

    @Test func aLongNameLeavesTheOtherSpacesInView() {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: [200, 60, 60], current: 0))
        bar.open()
        #expect(bar.row.limit == 0)
        #expect(bar.row.items[0].width > SpaceRow.itemWidth)
    }

    @Test(arguments: [SpaceButtonSide.left, .right])
    func fiveSpacesAreAllInView(side: SpaceButtonSide) {
        for count in 2...5 {
            let bar = PhoneTabBar()
            bar.update(.init(width: 362, names: Array(repeating: 60, count: count), current: 1, side: side))
            bar.open()
            #expect(bar.row.limit == 0)
            // The name, while there is room for it.
            #expect((bar.row.items[1].width > SpaceRow.itemWidth) == (count < 4))
        }
    }
}
