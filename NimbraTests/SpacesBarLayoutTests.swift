import Foundation
import Testing
import UIKit
@testable import Nimbra

/// Where the phone's bar puts everything, how its row of Spaces scrolls, and what a finger
/// on it picks.
struct SpacesBarLayoutTests {
    /// An iPhone 17 Pro's: 402 less the margins.
    private let bar = TabBarGeometry(width: 362, hasSpaces: true)

    private func row(_ count: Int, named: Int = 0, name: CGFloat = 60) -> SpaceRow {
        SpaceRow(names: Array(repeating: name, count: count), named: named, view: bar.spaces(1).width - SpaceRow.addWidth)
    }

    // MARK: The two shapes

    @Test func closedTheTabsFillWhatTheButtonLeaves() {
        #expect(bar.tabs(0) == BarSpan(x: 0, width: 292))
        #expect(bar.spaces(0) == BarSpan(x: 300, width: 62))
    }

    @Test func openTheTabsAreTheCircleAndTheSpacesTheRest() {
        #expect(bar.tabs(1) == BarSpan(x: 0, width: 62))
        #expect(bar.spaces(1) == BarSpan(x: 70, width: 292))
    }

    @Test(arguments: [-0.05, 0, 0.3, 0.7, 1, 1.05])
    func theShapesNeverOverlapNorLeaveTheBar(progress: Double) {
        let (tabs, spaces) = (bar.tabs(progress), bar.spaces(progress))
        #expect(abs(spaces.x - tabs.end - TabBarGeometry.gap) < 0.001)
        #expect(abs(spaces.end - bar.width) < 0.001)
    }

    @Test func withoutSpacesTheTabsStayInTheMiddle() {
        let alone = TabBarGeometry(width: 362, hasSpaces: false)
        #expect(alone.tabs(0) == BarSpan(x: 41, width: 280))
        #expect(alone.tabs(1) == alone.tabs(0))
        // Narrower than the pill: all there is.
        #expect(TabBarGeometry(width: 250, hasSpaces: false).tabs(0) == BarSpan(x: 0, width: 250))
    }

    @Test func theOpenTabTravelsToTheCircle() {
        let mailboxes = bar.tab(1, of: 3, 0)
        #expect(mailboxes.mid == 146)
        #expect(bar.tab(1, of: 3, 1).mid == 31)
        #expect(bar.highlight(1, of: 3, 1) == TabBarGeometry.circle)
    }

    @Test func thePagesRoomLeavesOutTheSafeArea() {
        #expect(TabBarGeometry.room(safeArea: 34) == 49)
        #expect(TabBarGeometry.room(safeArea: 0) == 83)
        #expect(TabBarGeometry.room(safeArea: 300) == 0)
    }

    @Test func rightToLeftMirrorsTheBar() {
        #expect(bar.spaces(0).mirrored(in: bar.width) == BarSpan(x: 0, width: 62))
        #expect(bar.tabs(1).mirrored(in: bar.width) == BarSpan(x: 300, width: 62))
        let span = BarSpan(x: 12, width: 44)
        #expect(span.mirrored(in: 250).mirrored(in: 250) == span)
    }

    @Test func labelsGoFirstAndSpacesComeLast() {
        #expect(TabBarGeometry.early(0) == 1)
        #expect(TabBarGeometry.early(0.6) == 0)
        #expect(TabBarGeometry.late(0.4) == 0)
        #expect(TabBarGeometry.late(1) == 1)
    }

    // MARK: The row

    @Test func aRowThatFitsDoesNotScroll() {
        let row = row(3)
        #expect(row.limit == 0)
        #expect(row.items.map(\.x) == [22, 148, 196])
        #expect(row.items[0].width == 122)
        #expect(row.centring(2) == 0)
    }

    @Test func aLongRowScrollsToItsLast() {
        let row = row(8, named: 7)
        #expect(row.limit > 0)
        #expect(row.centring(7) == row.limit)
        #expect(row.centring(0) == 0)
        // At the end the last one is whole, clear of +.
        #expect(row.items[7].end - row.limit <= row.view)
        #expect(row.centring(20) == 0)
    }

    @Test func aLongNameIsCapped() {
        #expect(SpaceRow.namedWidth(400, view: 250) == SpaceRow.longestItem)
        // On a narrow screen, room is left for the Space beside it.
        #expect(SpaceRow.namedWidth(400, view: 150) == 94)
        #expect(SpaceRow.namedWidth(0, view: 0) == SpaceRow.itemWidth)
        #expect(SpaceRow.nameWidth(400, view: 250) == SpaceRow.longestItem - SpaceRow.nameStart - SpaceRow.nameEnd)
    }

    @Test func everySpaceComesOutOfTheButton() {
        let open = BarSpan(x: 200, width: 44)
        #expect(SpaceRow.item(open, scroll: 50, 0) == BarSpan(x: 0, width: 62))
        #expect(SpaceRow.item(open, scroll: 50, 1) == BarSpan(x: 150, width: 44))
        #expect(SpaceRow.wash(open, scroll: 50, 0) == TabBarGeometry.circle)
    }

    @Test func theFingerFindsTheNearestSpace() {
        let row = row(8)
        #expect(row.target(x: 10, y: 20, scroll: 0) == .space(0))
        #expect(row.target(x: -40, y: 20, scroll: 0) == .space(0))
        #expect(row.target(x: row.items[2].mid, y: 20, scroll: 0) == .space(2))
        #expect(row.target(x: row.items[5].mid - 100, y: 20, scroll: 100) == .space(5))
        #expect(row.target(x: row.view + 10, y: 20, scroll: 0) == .add)
    }

    @Test func wellAboveTheBarNothingIsPicked() {
        #expect(row(3).target(x: 10, y: -71, scroll: 0) == nil)
        #expect(row(3).target(x: 10, y: -60, scroll: 0) == .space(0))
    }

    @Test func theRowScrollsUnderAFingerAtItsEnds() {
        let row = row(8)
        #expect(row.edgeSpeed(x: 10, scroll: 0) == 0)
        #expect(row.edgeSpeed(x: 10, scroll: 50) < 0)
        #expect(row.edgeSpeed(x: row.view - 5, scroll: 0) > 0)
        #expect(row.edgeSpeed(x: row.view - 5, scroll: row.limit) == 0)
        #expect(row.edgeSpeed(x: row.view / 2, scroll: 50) == 0)
        // On + it stands still.
        #expect(row.edgeSpeed(x: row.view + 20, scroll: 0) == 0)
    }

    @Test func addComesAfterTheSpacesOnEitherSide() {
        let right = row(3)
        #expect(right.items[2].end + SpaceRow.itemGap == right.view)
        #expect(right.add == right.view)
        let left = SpaceRow(names: [60, 60, 60], named: 0, view: right.view, atEnd: false)
        #expect(left.items.map(\.x) == [4, 130, 178])
        #expect(left.add == 226)
        #expect(left.target(x: 230, y: 20, scroll: 0) == .add)
        #expect(left.target(x: 215, y: 20, scroll: 0) == .space(2))
        // More than fit: it stays at the end, and they scroll beside it.
        let long = SpaceRow(names: Array(repeating: 60, count: 8), named: 0, view: right.view, atEnd: false)
        #expect(long.add == long.view)
    }

    // MARK: Scrolling

    /// A minute of frames at most, until it rests.
    private func settle(_ scroll: inout SpaceRowScroll) {
        for _ in 0..<3600 where !scroll.step(1.0 / 60) { return }
        Issue.record("It never came to rest")
    }

    @Test func aFlickCoastsAndRests() {
        var scroll = SpaceRowScroll()
        scroll.limit = 400
        scroll.release(velocity: 900)
        settle(&scroll)
        #expect(scroll.offset > 100 && scroll.offset < 400)
        #expect(scroll.velocity == 0)
    }

    @Test func pastAnEndItComesBack() {
        var scroll = SpaceRowScroll()
        scroll.limit = 100
        scroll.drag(by: -10)
        scroll.drag(by: -100)
        // Stiffer past the end, and never drawn far.
        #expect(scroll.offset == -45)
        #expect(scroll.shown == -SpaceRowScroll.overscroll)
        scroll.release(velocity: 0)
        settle(&scroll)
        #expect(scroll.offset == 0)
    }

    @Test func itGlidesToASpaceAndNoFurtherThanItsEnd() {
        var scroll = SpaceRowScroll()
        scroll.limit = 100
        scroll.glide(to: 60)
        settle(&scroll)
        #expect(scroll.offset == 60)
        scroll.glide(to: 500)
        settle(&scroll)
        #expect(scroll.offset == 100)
    }

    @Test func aFingerAtAnEdgePushesItToTheEnd() {
        var scroll = SpaceRowScroll()
        scroll.limit = 50
        for _ in 0..<120 { _ = scroll.step(1.0 / 60, push: 400) }
        #expect(scroll.offset == 50)
    }

    // MARK: The finger

    @Test func whatAMovingFingerDoes() {
        #expect(SpaceDrag(wasOpen: false, scrolls: true) == .slide)
        #expect(SpaceDrag(wasOpen: true, scrolls: true) == .scroll)
        #expect(SpaceDrag(wasOpen: true, scrolls: false) == .slide)
    }

    @Test func aSlideThatHardlyMovesLeavesTheRowOpen() {
        // + comes under the finger that pressed the button: not New Space by accident.
        var slide = SpaceSlide(current: 1, wasOpen: false)
        let changed = slide.move(to: .add, isOnButton: true)
        #expect(!changed)
        #expect(slide.space == 1)
        #expect(slide.outcome == .stay)
    }

    @Test func aSlidePicksWhatIsUnderTheFinger() {
        var slide = SpaceSlide(current: 1, wasOpen: false)
        var outcomes: [SpaceSlide.Outcome] = []
        var changes: [Bool] = []
        for target: SpaceRow.Target? in [.space(2), .space(2), .add, nil] {
            changes.append(slide.move(to: target))
            outcomes.append(slide.outcome)
        }
        #expect(changes == [true, false, true, true])
        #expect(outcomes == [.pick(2), .pick(2), .add, .cancel])
        #expect(slide.space == nil)
    }

    @Test("A glyph on a Space's colour is white, or black where white doesn't read")
    func glyphOnFill() {
        #expect(SpaceInk.onFill(UIColor(rgb: 0x6D5CF6)) == .white)
        #expect(SpaceInk.onFill(UIColor(rgb: 0xF2C744)) == .black)
    }
}
