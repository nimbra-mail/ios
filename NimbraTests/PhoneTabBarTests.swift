import SwiftUI
import Testing
@testable import Nimbra

/// The phone's bar as it opens, folds, picks and steps aside.
@MainActor
struct PhoneTabBarTests {
    private func bar(_ count: Int = 3, current: Int = 0) -> PhoneTabBar {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: Array(repeating: 60, count: count), current: current))
        return bar
    }

    /// `index`'s middle in the open row, where a finger points at it.
    private func middle(of index: Int, in bar: PhoneTabBar) -> CGFloat {
        bar.row.items[index].mid - bar.scroll.offset
    }

    @Test func itOpensWithTheSpaceShownInView() {
        let bar = bar(12, current: 11)
        bar.open()
        #expect(bar.isOpen)
        #expect(bar.scroll.offset == bar.row.limit)
    }

    @Test func withoutSpacesItNeverOpens() {
        let bar = bar(0)
        bar.open()
        #expect(!bar.isOpen)
    }

    @Test func pickingTheSpaceShownFolds() {
        let bar = bar()
        bar.open()
        bar.pick(0)
        #expect(!bar.isOpen)
        #expect(bar.ticks == 0)
    }

    @Test func pickingAnotherShowsItThenFolds() async throws {
        let bar = bar()
        bar.open()
        bar.pick(2)
        #expect(bar.isOpen)
        #expect(bar.named == 2)
        #expect(bar.ticks == 1)
        for _ in 0..<50 where bar.isOpen { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!bar.isOpen)
        #expect(bar.content.current == 2)
    }

    @Test func slidingFromTheButtonNamesTheSpaceUnderTheFinger() {
        let bar = bar()
        bar.dragged(x: 261, y: 31)
        #expect(bar.isOpen)
        #expect(bar.named == 0)
        bar.dragged(x: middle(of: 1, in: bar), y: 31)
        #expect(bar.named == 1)
        // Not shown until the finger lifts.
        #expect(bar.content.current == 0)
        #expect(bar.dragEnded(velocity: 0) == .pick(1))
    }

    @Test func onTheLeftTheButtonOpensUnderTheFingerToo() {
        let bar = PhoneTabBar()
        bar.update(.init(width: 362, names: [60, 60, 60], current: 1, side: .left))
        // The button's middle, where the first Space comes: it counts only once the finger
        // went elsewhere.
        let button: CGFloat = 31
        bar.dragged(x: button, y: 31)
        #expect(bar.isOpen)
        #expect(bar.named == 1)
        bar.dragged(x: button + 2, y: 31)
        #expect(bar.dragEnded(velocity: 0) == .stay)
        bar.fold()
        bar.dragged(x: button, y: 31)
        bar.dragged(x: middle(of: 2, in: bar), y: 31)
        #expect(bar.dragEnded(velocity: 0) == .pick(2))
    }

    @Test func aSecondTapThatFollowsAtOncePicksNothing() {
        let bar = bar()
        let now = ContinuousClock.now
        bar.open()
        #expect(!bar.takesTaps(now: now + .milliseconds(200)))
        #expect(bar.takesTaps(now: now + .seconds(2)))
    }

    @Test func aFingerRestingOnTheButtonDoesNotScrollTheRow() async throws {
        let bar = bar(12)
        bar.dragged(x: 261, y: 31)
        try await Task.sleep(for: .milliseconds(200))
        #expect(bar.scroll.offset == 0)
        #expect(bar.dragEnded(velocity: 0) == .stay)
    }

    @Test func aSlideTakenAwayPicksNothing() {
        let bar = bar()
        bar.dragged(x: 261, y: 31)
        bar.dragged(x: middle(of: 1, in: bar), y: 31)
        bar.dragCancelled()
        #expect(!bar.isOpen)
        #expect(bar.named == 0)
    }

    @Test func aDragOnALongOpenRowScrollsIt() {
        let bar = bar(12)
        bar.open()
        bar.dragged(x: 200, y: 31)
        bar.dragged(x: 140, y: 31)
        #expect(bar.scroll.offset == 60)
        #expect(bar.slide == nil)
        #expect(bar.dragEnded(velocity: 0) == nil)
        #expect(bar.isOpen)
    }

    @Test func steppingAsideFoldsIt() {
        let bar = bar()
        bar.open()
        bar.set(visible: false, animated: false)
        #expect(!bar.isShown)
        #expect(!bar.isOpen)
        bar.set(visible: true, animated: false)
        #expect(bar.isShown)
    }

    @Test func theLastSpaceGoneFoldsIt() {
        let bar = bar()
        bar.open()
        bar.update(.init(width: 362, names: [], current: 0))
        #expect(!bar.isOpen)
        #expect(!bar.geometry.hasSpaces)
    }
}
