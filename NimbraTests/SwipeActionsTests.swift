import CoreGraphics
import Testing
@testable import Nimbra

/// The swipe rows' sizes and decisions (`SwipeMetrics`), as DIA's.
struct SwipeActionsTests {
    private let inset = SwipeMetrics.edgeInset

    @Test func openRowShowsEveryButtonAtFullWidth() {
        // Two buttons: 72 + 6 + 72, 12 from the content, 8 from the edge.
        #expect(SwipeMetrics.openDistance(count: 2, edgeInset: inset) == 170)
        #expect(SwipeMetrics.openDistance(count: 1, edgeInset: inset) == 92)
        let (width, gap) = SwipeMetrics.buttonSize(available: 150, count: 2)
        #expect(width == 72)
        #expect(gap == 6)
    }

    @Test func narrowButtonsKeepAGapOfAnEighth() {
        let (width, gap) = SwipeMetrics.buttonSize(available: 34, count: 2)
        #expect(width < 48)
        #expect(abs(gap - width / 8) < 0.001)
        #expect(abs(2 * width + gap - 34) < 0.001)
    }

    @Test func fullSwipeThresholdIsSixtyPercentAndPastTheOpenRow() {
        #expect(SwipeMetrics.fullThreshold(width: 402, count: 1, edgeInset: inset) == 402 * 0.6)
        // A narrow row: always well past the buttons.
        #expect(SwipeMetrics.fullThreshold(width: 200, count: 2, edgeInset: inset) == CGFloat(170 + 48))
    }

    @Test func followsTheFingerThenRubberBands() {
        // Up to the buttons it follows exactly, both ways.
        #expect(SwipeMetrics.resisted(-100, width: 402, count: 2, canFullSwipe: false, edgeInset: inset) == -100)
        // Past them, it gives ever less.
        let past = SwipeMetrics.resisted(-300, width: 402, count: 2, canFullSwipe: false, edgeInset: inset)
        #expect(past < -170 && past > -300)
        // A full swipe follows to the row's width.
        #expect(SwipeMetrics.resisted(350, width: 402, count: 1, canFullSwipe: true, edgeInset: inset) == 350)
        // With no actions that way, it only rubber-bands.
        let none = SwipeMetrics.resisted(60, width: 402, count: 0, canFullSwipe: false, edgeInset: inset)
        #expect(none > 0 && none < 60)
        #expect(SwipeMetrics.rubberBand(10_000, dimension: 402) < 402)
    }

    @Test func releaseOpensPastHalfWayClosesUnderAndRunsPastTheThreshold() {
        let open = SwipeMetrics.openDistance(count: 2, edgeInset: inset)
        #expect(SwipeMetrics.release(offset: -100, velocity: 0, count: 2, isPastThreshold: false, edgeInset: inset) == .open(-open))
        #expect(SwipeMetrics.release(offset: -40, velocity: 0, count: 2, isPastThreshold: false, edgeInset: inset) == .close)
        // A flick carries it open; one back the other way shuts it.
        #expect(SwipeMetrics.release(offset: -40, velocity: -800, count: 2, isPastThreshold: false, edgeInset: inset) == .open(-open))
        #expect(SwipeMetrics.release(offset: -100, velocity: 1_000, count: 2, isPastThreshold: false, edgeInset: inset) == .close)
        #expect(SwipeMetrics.release(offset: 60, velocity: 0, count: 1, isPastThreshold: false, edgeInset: inset) == .open(92))
        #expect(SwipeMetrics.release(offset: -300, velocity: 0, count: 2, isPastThreshold: true, edgeInset: inset) == .run)
    }

    @Test func eachThreadHasItsOwnRowKey() {
        let a = MailThread.ID(account: "a", thread: "1")
        let b = MailThread.ID(account: "a1", thread: "")
        #expect(ThreadSwipes.key(a) != ThreadSwipes.key(b))
        #expect(ThreadSwipes.key(a) == ThreadSwipes.key(MailThread.ID(account: "a", thread: "1")))
    }
}
