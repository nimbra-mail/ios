import Foundation
import NimbraCore
import SwiftUI
import Testing
@testable import Nimbra

/// The bar's folder button: what it lists, the finger that picks, and following the account.
@MainActor
struct BarFoldersTests {
    private func app(_ accounts: [NimbraCore.Account] = [Fixture.gmail, Fixture.imap]) async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: accounts))
        app.inboxFollowsMailboxes = true
        await app.start()
        return app
    }

    private let sent = ListChoice.listing(.every(.sent))
    private let trash = ListChoice.listing(.every(.trash))

    /// The inbox where the button is, Sent and Trash above it, and a label scrolled out of sight.
    private func bar() -> PhoneTabBar {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: [60, 60], current: 0, stops: 3))
        bar.spots = [
            .inbox: .init(frame: CGRect(x: 0, y: 700, width: 362, height: 54)),
            sent: .init(frame: CGRect(x: 0, y: 650, width: 180, height: 47)),
            trash: .init(frame: CGRect(x: 182, y: 650, width: 180, height: 47)),
            .listing(ListingKey(account: "g1", mailbox: .label(id: "L1"))): .init(frame: CGRect(x: 0, y: 300, width: 90, height: 40), isLabel: true),
        ]
        bar.labelsFrame = CGRect(x: 0, y: 400, width: 362, height: 170)
        return bar
    }

    private var later: ContinuousClock.Instant { .now + .seconds(1) }

    // MARK: The finger

    @Test func aFingerPicksTheFolderItLiftsOn() {
        let bar = bar()
        bar.browse()
        bar.browsed(to: CGPoint(x: 50, y: 720))
        #expect(bar.markedFolder == nil)
        bar.browsed(to: CGPoint(x: 50, y: 670))
        #expect(bar.markedFolder == sent)
        bar.browsed(to: CGPoint(x: 250, y: 670))
        #expect(bar.markedFolder == trash)
        #expect(bar.browseEnded(now: later) == trash)
        #expect(!bar.isBrowsing)
        #expect(bar.markedFolder == nil)
    }

    @Test func aQuickFlickOnlyBringsThemUp() {
        let bar = bar()
        bar.browse()
        bar.browsed(to: CGPoint(x: 50, y: 720))
        bar.browsed(to: CGPoint(x: 250, y: 670))
        #expect(bar.browseEnded(now: .now) == nil)
        #expect(bar.isBrowsing)
    }

    @Test func liftingWhereItStartedLeavesThemUp() {
        let bar = bar()
        bar.browse()
        bar.browsed(to: CGPoint(x: 50, y: 720))
        bar.browsed(to: CGPoint(x: 60, y: 710))
        #expect(bar.browseEnded(now: later) == nil)
        #expect(bar.isBrowsing)
        bar.fold()
        #expect(!bar.isBrowsing)
    }

    @Test func aFingerAwayFromThemPicksNothing() {
        let bar = bar()
        bar.browse()
        bar.browsed(to: CGPoint(x: 50, y: 720))
        bar.browsed(to: CGPoint(x: 50, y: 670))
        // On a label, but scrolled out of the panel.
        bar.browsed(to: CGPoint(x: 20, y: 310))
        #expect(bar.markedFolder == nil)
        #expect(bar.browseEnded(now: later) == nil)
        #expect(!bar.isBrowsing)
    }

    @Test func oneThingRisesAtATime() {
        let bar = bar()
        bar.browse()
        bar.rise()
        #expect(!bar.isChoosing)
        bar.fold()
        bar.rise()
        bar.browse()
        #expect(!bar.isBrowsing)
        bar.fold()
        bar.browse()
        bar.open()
        #expect(bar.isOpen)
        #expect(!bar.isBrowsing)
    }

    // MARK: The button's room

    @Test func theNameHasWhatSearchAndComposeLeave() {
        let geometry = TabBarGeometry(width: 362, hasSpaces: true)
        #expect(geometry.folderPill(0) == BarSpan(x: 4, width: 180))
        #expect(geometry.folderAction(0, 0) == BarSpan(x: 184, width: 52))
        #expect(geometry.folderAction(1, 0).end == 288)
        #expect(geometry.folderPill(1) == BarSpan(x: 0, width: TabBarGeometry.height))
    }

    // MARK: The folders

    @Test func theyAreTheShownAccountsOrEveryOnes() async {
        let app = await app()
        #expect(app.barLabelsAccount == nil)
        #expect(app.barFolders.map(\.list) == app.everyAccountMailboxes.map { .listing(.every($0)) } + [.templates])
        app.showAccount("g1")
        #expect(app.barLabelsAccount?.id == "g1")
        #expect(app.barFolders.map(\.list) == [.listing(ListingKey(account: "g1", mailbox: .starred)), .templates])
    }

    @Test func theFolderFollowsTheAccount() async {
        let app = await app()
        app.showAccount("g1")
        #expect(app.followed(.listing(.every(.starred))) == .listing(ListingKey(account: "g1", mailbox: .starred)))
        // An account without it, and a label of another account: the inbox.
        #expect(app.followed(.listing(.every(.allMail))) == .inbox)
        #expect(app.followed(.listing(ListingKey(account: "i1", mailbox: .label(id: "x")))) == .inbox)
        let own = ListChoice.listing(ListingKey(account: "g1", mailbox: .label(id: "L1")))
        #expect(app.followed(own) == own)
        app.showAccount(nil)
        #expect(app.followed(.listing(ListingKey(account: "g1", mailbox: .sent))) == .listing(.every(.sent)))
        #expect(app.followed(own) == .inbox)
        #expect(app.followed(.scheduled(ScheduledList(account: "g1"))) == .scheduled(.every))
        #expect(app.followed(.templates) == .templates)
    }

    @Test func aDeletedLabelIsGone() async throws {
        let app = await app()
        let label = try #require(app.labels("g1").first)
        let list = ListChoice.listing(ListingKey(account: "g1", mailbox: .label(id: label.id)))
        #expect(!app.isGone(list))
        #expect(app.folderName(list) == label.name)
        #expect(app.isGone(.listing(ListingKey(account: "g1", mailbox: .label(id: "nowhere")))))
        #expect(!app.isGone(.inbox))
    }
}
