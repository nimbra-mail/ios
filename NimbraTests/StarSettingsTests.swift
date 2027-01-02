import Testing
@testable import Nimbra

/// Settings › Lists and swipes › Star: everything about the star, in one group.
struct StarSettingsTests {
    @Test func theStarGroupHasEveryRowAboutTheStarInOrder() {
        #expect(StarSettingsRow.shown(starredFirst: true, autoStar: true) == [.starredFirst, .collapse, .autoStar, .senderList])
    }

    @Test func collapseIsThereOnlyWithStarredFirst() {
        #expect(StarSettingsRow.shown(starredFirst: false, autoStar: true) == [.starredFirst, .autoStar, .senderList])
    }

    @Test func theSwitchStaysInTheGroupAndItsListNeedsItOn() {
        #expect(StarSettingsRow.shown(starredFirst: false, autoStar: false) == [.starredFirst, .autoStar])
    }
}
