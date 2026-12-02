import SwiftUI

/// The composer's sheet on the iPad (04 · Compose): the system's page, at most 720 pt wide
/// and 820 pt tall (1040 standing up), centered. The iPhone's sheet stays the usual one.
struct ComposeSheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        var size = PagePresentationSizing.page.proposedSize(for: root, context: context)
        let width = size.width ?? Self.width
        size.width = min(width, Self.width)
        // Standing up, the page is taller than it is wide.
        size.height = size.height.map { min($0, $0 > width ? 1040 : 820) }
        return size
    }

    private static let width: CGFloat = 720
}

extension PresentationSizing where Self == ComposeSheetSizing {
    static var compose: ComposeSheetSizing { ComposeSheetSizing() }
}
