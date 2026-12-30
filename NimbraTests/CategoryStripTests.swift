import CoreGraphics
import Testing
@testable import Nimbra

/// The inbox's boxes share the screen's width while they fit, and scroll when they do not.
@MainActor
struct CategoryStripTests {
    @Test func boxesThatFitShareTheWidthEvenly() {
        let widths = CategoryStripLayout.widths([40, 80, 100, 90], room: 370, margin: 16)
        #expect(widths == [55, 95, 115, 105])
        #expect(widths.reduce(0, +) == 370)
    }

    @Test(arguments: [[60, 90, 100, 81], [98, 135, 175, 150], [30, 60, 120, 125]] as [[CGFloat]])
    func whenTheyDoNotFitTheEdgeCutsThroughOne(_ contents: [CGFloat]) {
        let room: CGFloat = 370 - (contents[0] == 30 ? 40 : 0)
        let widths = CategoryStripLayout.widths(contents, room: room, margin: 16)
        let air = widths[0] - contents[0]
        #expect(CategoryStripLayout.loose.contains(air))
        #expect(widths.reduce(0, +) > room)
        let edge = room + 16
        var x: CGFloat = 0
        let cut = zip(contents, widths).contains { content, width in
            defer { x += width }
            return edge > x + air / 2 && edge < x + air / 2 + content
        }
        #expect(cut)
    }

    @Test func theStripFoldsWithoutMovingTheList() {
        for line in [20, 28, 40] as [CGFloat] {
            let metrics = CategoryStripMetrics(line: line, icon: line)
            // Big enough for a finger folded, and the list leaves what the open strip takes more.
            #expect(metrics.touchHeight(folded: true) >= 44)
            #expect(CategoryStripMetrics.below + metrics.room >= metrics.open - metrics.folded)
        }
    }
}
