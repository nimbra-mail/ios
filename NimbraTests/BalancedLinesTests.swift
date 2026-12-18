import SwiftUI
import Testing
import UIKit
@testable import Nimbra

@MainActor
struct BalancedLinesTests {
    @Test(arguments: [101.25, 101.5, 101.75])
    func aFractionalWidthNeverMeasuresTheSameCandidateTwice(width: CGFloat) {
        var measured: Set<CGFloat> = []
        var repeated = false
        let result = BalancedLines().balancedWidth(in: width) { candidate in
            // Stop a repeating search so the regression test fails rather than hangs.
            if !measured.insert(candidate).inserted {
                repeated = true
                return false
            }
            return candidate < 101
        }
        #expect(!repeated)
        #expect(result == 101)
    }

    @Test func theFullWidthIsKeptWhenNarrowingWouldAddALine() {
        let width: CGFloat = 101.5
        var measured: Set<CGFloat> = []
        var repeated = false
        let result = BalancedLines().balancedWidth(in: width) { candidate in
            if !measured.insert(candidate).inserted {
                repeated = true
                return false
            }
            return candidate < width
        }
        #expect(!repeated)
        #expect(result == width)
    }

    @Test func theSearchKeepsTheExistingWholePointBalance() {
        let result = BalancedLines().balancedWidth(in: 200) { $0 < 177 }
        #expect(result == 177)
    }

    @Test func theSearchStopsAtTheMinimumFractionWhenEveryWidthFits() {
        let result = BalancedLines().balancedWidth(in: 200.5) { _ in false }
        #expect(result >= 200.5 * 0.8)
        #expect(result <= 200.5 * 0.8 + 1)
    }

    @Test func swiftUILayoutMeasuringAFractionalFrameCompletes() {
        let view = BalancedLines {
            WidthThreshold {
                Text("Sample subject")
            }
        }
        .frame(width: 101.5)
        let host = UIHostingController(rootView: view)
        let measured = host.sizeThatFits(in: CGSize(width: 101.5, height: 100))
        #expect(measured.height == 20)
    }

    @Test(arguments: [101.5, 187.25, 390.5])
    func theActualSubjectKeepsItsLineCountAtFractionalWidths(width: CGFloat) {
        let subject = "A sample subject with several words that wraps across lines"
        let balanced = UIHostingController(rootView: SubjectTitle(subject: subject).frame(width: width))
        let plain = UIHostingController(rootView: Text(verbatim: subject)
            .nimbraText(.subject)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width))
        let proposal = CGSize(width: width, height: 1000)
        let size = balanced.sizeThatFits(in: proposal)
        let unbalanced = plain.sizeThatFits(in: proposal)
        #expect(size.height > 0 && size.height.isFinite)
        #expect(size.height == unbalanced.height)
    }
}

/// Models a text wrapping threshold at 101 points inside an actual SwiftUI layout pass.
private struct WidthThreshold: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 160
        return CGSize(width: width, height: width >= 101 ? 20 : 40)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
