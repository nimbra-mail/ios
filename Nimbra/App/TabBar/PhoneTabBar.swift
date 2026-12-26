import SwiftUI
import UIKit

/// The phone's bar, as state (drawn by `PhoneTabBarView`): whether it is on screen, whether
/// the Spaces are open in it, how their row is scrolled, and the finger sliding along them.
///
/// The app's own rather than the system's tab bar, which cannot fold into one icon.
@Observable
final class PhoneTabBar {
    /// What it lays out: the Spaces in their order (none, and it is the tabs alone).
    nonisolated struct Content: Equatable, Sendable {
        /// The bar's width.
        var width: CGFloat = 0
        /// Each Space's name, as wide as it would like to be.
        var names: [CGFloat] = []
        /// The Space shown.
        var current = 0
    }

    /// On screen: a thread or a selection's actions take its place (`slidesTabBarAway`).
    private(set) var isShown = true
    /// `isShown`, before the turn of the run loop that shows it.
    @ObservationIgnored private(set) var willBeShown = true
    /// The Spaces are open, the tabs folded into the open one's icon.
    private(set) var isOpen = false
    private(set) var content = Content()
    private(set) var scroll = SpaceRowScroll()
    private(set) var slide: SpaceSlide?
    /// Counts the light taps the finger feels: a Space picked, or another under the finger.
    private(set) var ticks = 0

    @ObservationIgnored private var drag: SpaceDrag?
    /// The finger, in the open row and under the bar's top.
    @ObservationIgnored private var finger = CGPoint.zero
    @ObservationIgnored private var folding: Task<Void, Never>?
    @ObservationIgnored private lazy var ticker = FrameTicker { [weak self] seconds in
        self?.step(seconds) ?? false
    }

    // MARK: Layout

    var geometry: TabBarGeometry {
        TabBarGeometry(width: content.width, hasSpaces: !content.names.isEmpty)
    }

    /// The Space with its name and wash: the one under the finger, else the one shown.
    var named: Int { slide?.space ?? content.current }

    var row: SpaceRow {
        SpaceRow(names: content.names, named: named, view: rowView)
    }

    /// The open row's width, all but +.
    var rowView: CGFloat { geometry.spaces(1).width - SpaceRow.addWidth }

    /// The Spaces, their names or the one shown changed.
    func update(_ content: Content) {
        guard content != self.content else { return }
        withAnimation(isOpen ? Self.highlightAnimation : nil) {
            self.content = content
            if content.names.isEmpty {
                isOpen = false
                slide = nil
                drag = nil
            }
        }
        scroll.limit = row.limit
        guard isOpen, slide == nil, drag == nil else { return }
        reveal(content.current)
    }

    // MARK: Opening

    func open() {
        folding?.cancel()
        guard !isOpen, !content.names.isEmpty else { return }
        let row = row
        scroll.limit = row.limit
        scroll.jump(to: row.centring(content.current))
        withAnimation(Self.foldAnimation) { isOpen = true }
    }

    func fold() {
        folding?.cancel()
        guard isOpen else { return }
        drag = nil
        withAnimation(Self.foldAnimation) {
            isOpen = false
            slide = nil
        }
    }

    /// Folds once the Space picked has been seen in the row.
    func foldSoon() {
        folding?.cancel()
        guard isOpen else { return }
        folding = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.fold()
        }
    }

    /// Shows the Space at `index` as picked, ahead of its mail; the tap on the one shown
    /// only folds the bar.
    func pick(_ index: Int) {
        guard content.names.indices.contains(index) else { return fold() }
        guard index != content.current else {
            // Slid to and back: seen for a moment, as another would be.
            if slide != nil { endSlide(); foldSoon() } else { fold() }
            return
        }
        withAnimation(Self.highlightAnimation) {
            content.current = index
            slide = nil
        }
        ticks += 1
        scroll.limit = row.limit
        reveal(index)
        foldSoon()
    }

    /// Scrolls the row to a Space.
    func reveal(_ index: Int) {
        guard isOpen else { return }
        let to = row.centring(index)
        if UIAccessibility.isReduceMotionEnabled {
            scroll.jump(to: to)
        } else {
            scroll.glide(to: to)
            ticker.start()
        }
    }

    // MARK: The finger

    /// A finger moved on the Spaces, now at `x` in the open row and `y` under the bar's top.
    func dragged(x: CGFloat, y: CGFloat) {
        if drag == nil {
            folding?.cancel()
            let kind = SpaceDrag(wasOpen: isOpen, scrolls: row.limit > 0)
            drag = kind
            finger = CGPoint(x: x, y: y)
            scroll.hold()
            if kind == .slide {
                slide = SpaceSlide(current: content.current, wasOpen: isOpen)
                open()
                ticks += 1
                ticker.start()
            }
        }
        let moved = finger.x - x
        finger = CGPoint(x: x, y: y)
        switch drag {
        case .scroll: scroll.drag(by: moved)
        case .slide: follow()
        case nil: break
        }
    }

    /// The finger lifted, moving at `velocity` along the row. What it picked, when it slid.
    func dragEnded(velocity: CGFloat) -> SpaceSlide.Outcome? {
        let ended = drag
        drag = nil
        switch ended {
        case .scroll:
            scroll.release(velocity: -velocity)
            ticker.start()
            return nil
        case .slide:
            return slide?.outcome
        case nil:
            return nil
        }
    }

    /// The system took the finger (a menu, a call): nothing is picked.
    func dragCancelled() {
        guard let ended = drag else { return }
        drag = nil
        switch ended {
        case .scroll: ticker.start()
        case .slide: fold()
        }
    }

    /// The finger lifted without picking another Space: the row stays, on the one shown.
    func endSlide() {
        withAnimation(Self.highlightAnimation) { slide = nil }
        scroll.limit = row.limit
        reveal(content.current)
    }

    /// Finds what is under the finger.
    private func follow() {
        guard var moved = slide else { return }
        guard moved.move(to: row.target(x: finger.x, y: finger.y, scroll: scroll.offset)) else {
            slide = moved
            return
        }
        withAnimation(Self.highlightAnimation) { slide = moved }
        scroll.limit = row.limit
        ticks += 1
    }

    /// A frame of the row moving by itself; false once it rests.
    private func step(_ seconds: TimeInterval) -> Bool {
        guard isOpen, drag != .scroll else { return false }
        let push = slide == nil ? 0 : row.edgeSpeed(x: finger.x, scroll: scroll.offset)
        let moves = scroll.step(seconds, push: push)
        guard slide != nil else { return moves }
        if push != 0 { follow() }
        // A finger resting at an edge keeps the row going.
        return true
    }

    // MARK: Off and on screen

    /// Slides the bar away past the screen's bottom edge, folded, or back.
    ///
    /// Animated, on the next turn of the run loop: UIKit says so from inside the update that
    /// pushes or pops the page, whose own transaction would take the slide's animation.
    func set(visible: Bool, animated: Bool = true) {
        guard willBeShown != visible else { return }
        willBeShown = visible
        guard animated else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isShown = visible
                if !visible { foldAtOnce() }
            }
            return
        }
        DispatchQueue.main.async { [self] in
            guard willBeShown == visible, isShown != visible else { return }
            if !visible { fold() }
            withAnimation(Self.slideAnimation(visible: visible)) { isShown = visible }
        }
    }

    private func foldAtOnce() {
        folding?.cancel()
        isOpen = false
        slide = nil
        drag = nil
    }

    // MARK: Motion

    /// The bar opening and folding. With Reduce Motion, at once.
    private static var foldAnimation: Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.36, dampingFraction: 0.72)
    }

    /// The highlight going from a Space to another, and a name coming in.
    static var highlightAnimation: Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.25)
    }

    /// Back with the pop, and away before the thread lands; a cross-fade with Reduce Motion.
    private static func slideAnimation(visible: Bool) -> Animation {
        if UIAccessibility.isReduceMotionEnabled { return .easeInOut(duration: 0.25) }
        return .smooth(duration: visible ? 0.6 : 0.35)
    }
}

/// Calls back on every frame while there is something to move.
private final class FrameTicker: NSObject {
    /// Given the seconds since the last frame; false stops it.
    private let frame: (TimeInterval) -> Bool
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    init(frame: @escaping (TimeInterval) -> Bool) {
        self.frame = frame
    }

    func start() {
        guard link == nil else { return }
        last = nil
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        // Long after the last frame (the app was held up), no more than a short step.
        let seconds = min(0.05, max(0, link.timestamp - (last ?? link.timestamp)))
        last = link.timestamp
        guard !frame(seconds) else { return }
        link.invalidate()
        self.link = nil
    }
}

// MARK: - The pages

extension EnvironmentValues {
    /// The phone's bar, for the pages under it; nil where the system's bar is
    /// (`DuoSplitView`) or there is none.
    @Entry var phoneTabBar: PhoneTabBar?
    /// How much of a page's bottom the phone's bar covers, over the safe area.
    @Entry var tabBarRoom: CGFloat = 0
}

extension View {
    /// This page has the phone's bar over its foot: its list scrolls under the bar and its
    /// last row clear of it, and scrolling folds the Spaces. Not while something else
    /// `takesPlace` of the bar (a selection's actions).
    ///
    /// Each page keeps the room for itself, so a thread pushed over it never has it: its
    /// action bar comes and goes at the bar's place without a jump.
    func clearsTabBar(unless takesPlace: Bool = false) -> some View {
        modifier(TabBarRoom(isUp: !takesPlace))
    }

    /// While the Spaces are open, a tap on the page only folds them; a scroll is left to it.
    func foldsSpacesOnTap(_ bar: PhoneTabBar) -> some View {
        modifier(FoldOnTap(bar: bar))
    }
}

private struct TabBarRoom: ViewModifier {
    let isUp: Bool
    @Environment(\.tabBarRoom) private var room
    @Environment(\.phoneTabBar) private var tabBar

    func body(content: Content) -> some View {
        content
            // A bar for the page, so its foot fades under ours as under the system's.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if isUp, room > 0 {
                    Color.clear
                        .frame(height: room)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { tabBar?.fold() }
            }
    }
}

private struct FoldOnTap: ViewModifier {
    let bar: PhoneTabBar

    func body(content: Content) -> some View {
        content.highPriorityGesture(
            TapGesture().onEnded { bar.fold() },
            including: bar.isOpen ? .all : .subviews
        )
    }
}
