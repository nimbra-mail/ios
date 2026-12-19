import Foundation
import Testing
@testable import Nimbra

/// How the iPad's layout shares its width (#132): the sidebar docks only where the thread
/// keeps room beside it.
struct RegularColumnWidthsTests {
    @Test func theIPadMiniInLandscapeKeepsTheSidebar() {
        let widths = RegularColumnWidths(available: 1133, isLandscape: true)
        #expect(widths.canDockSidebar)
        #expect(widths.list == 384)
        // The sidebar, its inset, the list and the line leave the thread 420 pt.
        #expect(1133 - 320 - 8 - widths.list - 1 == 420)
    }

    @Test func theDuoInLandscapeFloatsTheSidebar() {
        #expect(AppLayout(width: 951) == .regular)
        let widths = RegularColumnWidths(available: 951, isLandscape: true)
        #expect(!widths.canDockSidebar)
        #expect(widths.list == 384)
        // The thread gets the rest: 566 pt, not the 238 pt beside a docked sidebar.
        #expect(951 - widths.list - 1 == 566)
    }

    @Test func theDuoInLandscapeWithInsetsStillFloatsAndFavorsTheThread() {
        let widths = RegularColumnWidths(available: 879, isLandscape: true)
        #expect(!widths.canDockSidebar)
        #expect(widths.list == 369)
        #expect(879 - widths.list - 1 > widths.list)
    }

    @Test func dockingNeedsTheWholeMinimumThread() {
        let threshold = RegularColumnWidths.sidebarWidth + RegularColumnWidths.sidebarInset
            + RegularColumnWidths.listWidth + RegularColumnWidths.separatorWidth
            + RegularColumnWidths.minimumReaderWidth
        #expect(RegularColumnWidths.minimumReaderWidth < 420)
        #expect(threshold < 1133)
        #expect(threshold > 951)
        #expect(!RegularColumnWidths(available: threshold - 1, isLandscape: true).canDockSidebar)
        #expect(RegularColumnWidths(available: threshold, isLandscape: true).canDockSidebar)
    }

    @Test func widerIPadsKeepTheDesignedColumns() {
        for width: CGFloat in [1180, 1194, 1210, 1366, 1376] {
            let widths = RegularColumnWidths(available: width, isLandscape: true)
            #expect(widths.canDockSidebar)
            #expect(widths.list == 384)
        }
    }

    @Test func portraitNeverDocksTheSidebar() {
        let widths = RegularColumnWidths(available: 1032, isLandscape: false)
        #expect(!widths.canDockSidebar)
        #expect(widths.list == 384)
    }

    @Test func theListNeverGetsNarrowerThanItsMinimum() {
        #expect(RegularColumnWidths(available: 700, isLandscape: true).list == RegularColumnWidths.minimumListWidth)
    }
}
