import SwiftUI

/// How an iPhone Duo's open screen is held, by the window's size (safe areas included):
/// the two halves side by side (landscape, the crease upright) or one above the other
/// (portrait, the crease across). Narrower than `minWidth` (the cover screen, a Split View
/// half) is no posture: the iPhone's layout.
nonisolated enum DuoPosture: Equatable, Sendable {
    case landscape
    case portrait

    /// Where the two-column layout starts (`AppLayout.duoWidth`).
    static let minWidth: CGFloat = 600

    /// The Duo's cover is wider than an ordinary iPhone's display.
    static let widestPhoneWidth: CGFloat = 440

    /// The cover and the unfolded landscape display reserve horizontal space for system bars.
    static func usesVerticalReaderToolbar(window: CGSize, sideInset: CGFloat, isPhone: Bool) -> Bool {
        guard isPhone, sideInset >= 44, window.width > widestPhoneWidth else { return false }
        return window.width < minWidth || (window.width > window.height && window.height >= minWidth)
    }

    init?(window size: CGSize) {
        guard size.width >= Self.minWidth else { return nil }
        self = size.width > size.height ? .landscape : .portrait
    }

    /// The list column's width (Figma: the crease's left edge, 445 of 890, in landscape;
    /// 300 in portrait, with the thread beside it).
    func listWidth(window size: CGSize) -> CGFloat {
        switch self {
        case .landscape: (size.width / 2).rounded()
        case .portrait: 300
        }
    }
}

extension View {
    /// The window's whole size, safe areas included, as it changes.
    func onWindowSizeChange(_ action: @escaping (CGSize) -> Void) -> some View {
        onGeometryChange(for: CGSize.self) { proxy in
            CGSize(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            )
        } action: { action($0) }
    }
}
