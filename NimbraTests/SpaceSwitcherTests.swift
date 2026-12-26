import CoreGraphics
import Testing
@testable import Nimbra

/// The sidebar's row of Spaces: what a sliding finger is on, and which way a swipe steps.
struct SpaceSwitcherTests {
    private let spaces = [
        "work": CGRect(x: 4, y: 4, width: 120, height: 54),
        "home": CGRect(x: 128, y: 4, width: 44, height: 54),
    ]
    private let add = CGRect(x: 248, y: 0, width: 48, height: 62)

    private func at(_ x: CGFloat, _ y: CGFloat = 31) -> SwitcherTarget? {
        SwitcherTarget.at(CGPoint(x: x, y: y), spaces: spaces, add: add)
    }

    @Test func theNearestSpaceIsUnderTheFinger() {
        #expect(at(20) == .space("work"))
        #expect(at(150) == .space("home"))
        // The empty room before + is the last Space's.
        #expect(at(230) == .space("home"))
    }

    @Test func addIsItselfAndAllPastIt() {
        #expect(at(260) == .add)
        #expect(at(400) == .add)
    }

    @Test func rightToLeftAddIsOnTheLeft() {
        let mirrored = spaces.mapValues { CGRect(x: 296 - $0.maxX, y: $0.minY, width: $0.width, height: $0.height) }
        let left = CGRect(x: 0, y: 0, width: 48, height: 62)
        #expect(SwitcherTarget.at(CGPoint(x: 20, y: 31), spaces: mirrored, add: left) == .add)
        #expect(SwitcherTarget.at(CGPoint(x: 280, y: 31), spaces: mirrored, add: left) == .space("work"))
    }

    @Test func wellAboveTheBandPicksNothing() {
        #expect(at(20, -71) == nil)
        #expect(at(20, -20) == .space("work"))
    }

    @Test func aSwipeStepsOnlyWhenFarAndSideways() {
        #expect(SpaceStep.of(CGPoint(x: -120, y: 10)) == 1)
        #expect(SpaceStep.of(CGPoint(x: 120, y: 10)) == -1)
        #expect(SpaceStep.of(CGPoint(x: 60, y: 0)) == nil)
        #expect(SpaceStep.of(CGPoint(x: 120, y: 90)) == nil)
    }
}
