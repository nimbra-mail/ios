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
        /// What the Space shown has to go between: every account and each one, or 1.
        var stops = 1
        /// The one shown; 0 is every account.
        var stop = 0
        /// The longest of their names, as wide as it would like to be.
        var accountName: CGFloat = 0
        /// The room over the bar.
        var above: CGFloat = 600
        /// Where the round button is.
        var side = SpaceButtonSide.right
    }

    /// On screen: a thread or a selection's actions take its place (`slidesTabBarAway`).
    private(set) var isShown = true
    /// `isShown`, before the turn of the run loop that shows it.
    @ObservationIgnored private(set) var willBeShown = true
    /// The Spaces are open, the tabs folded into the open one's icon.
    private(set) var isOpen = false
    private(set) var content = Content()
    /// The Space shown was tapped again in the open row, for its accounts.
    private var isUnfolded = false
    private(set) var scroll = SpaceRowScroll()
    private(set) var slide: SpaceSlide?
    /// Counts the light taps the finger feels: a Space picked, or another under the finger.
    private(set) var ticks = 0
    /// The accounts are up, in a column over the round button.
    private(set) var isChoosing = false
    /// The one marked in it: under the finger, or the one shown; nil when the finger is away.
    private(set) var marked: Int?
    /// The folders are up, in a panel over the bar (`FolderPanel`).
    private(set) var isBrowsing = false
    /// The one under the finger that brought them up.
    private(set) var markedFolder: ListChoice?
    /// Where each folder is on screen, and the part of it the labels scroll in.
    @ObservationIgnored var spots: [ListChoice: Spot] = [:]
    @ObservationIgnored var labelsFrame = CGRect.zero
    @ObservationIgnored private var browsing: Browsing?

    nonisolated struct Spot {
        var frame: CGRect
        /// It scrolls with the labels.
        var isLabel = false
    }

    /// A finger on the folders.
    private struct Browsing {
        let start = ContinuousClock.now
        /// What it was on first: lifting there only leaves the folders up.
        var first: ListChoice?
        var hasMoved = false
    }

    /// The button shows by itself that it can be held (`hint`).
    private(set) var isHinting = false
    /// Lifted for a moment while it does.
    private(set) var isLifted = false

    @ObservationIgnored private var drag: SpaceDrag?
    @ObservationIgnored private var opened: ContinuousClock.Instant?
    /// The finger, in the open row and under the bar's top.
    @ObservationIgnored private var finger = CGPoint.zero
    @ObservationIgnored private var folding: Task<Void, Never>?
    @ObservationIgnored private var hinting: Task<Void, Never>?
    @ObservationIgnored private lazy var ticker = FrameTicker { [weak self] seconds in
        self?.step(seconds) ?? false
    }

    // MARK: Layout

    var geometry: TabBarGeometry {
        TabBarGeometry(width: content.width, hasSpaces: !content.names.isEmpty)
    }

    /// The round button is there: it chooses the Space and the account.
    var hasAccounts: Bool { !content.names.isEmpty }

    /// The round button is on the left: Settings says so, or a right-to-left language
    /// mirrors the bar; not both.
    func isButtonOnLeft(_ direction: LayoutDirection) -> Bool {
        (direction == .rightToLeft) != (content.side == .left)
    }

    /// The Space with its name and wash: the one under the finger, else the one shown.
    var named: Int { slide?.space ?? content.current }

    var row: SpaceRow {
        SpaceRow(names: content.names, named: named, view: rowView, addAtEnd: content.side == .right, makesRoom: slide == nil)
    }

    /// The accounts are in a panel over the open row (`AccountStorey`): the Space shown was
    /// tapped again.
    var showsPanel: Bool { isOpen && isUnfolded && content.stops > 1 && slide == nil }

    /// The panel's height; 0 without it.
    var storey: CGFloat {
        showsPanel ? AccountStorey.height(rows: content.stops, above: content.above) : 0
    }

    /// Brings the panel up, or back down. It stays until something is picked.
    func unfold() {
        guard isOpen, content.stops > 1 else { return }
        folding?.cancel()
        withAnimation(Self.unfoldAnimation) { isUnfolded.toggle() }
        ticks += 1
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
            if content.stops < 2 { isChoosing = false }
        }
        scroll.limit = row.limit
        guard isOpen, slide == nil, drag == nil else { return }
        reveal(content.current)
    }

    // MARK: Opening

    /// A second tap this soon was meant for the button: the row has only just come under it.
    static let doubleTap: Duration = .milliseconds(400)

    /// Whether a tap on the open row counts.
    func takesTaps(now: ContinuousClock.Instant = .now) -> Bool {
        opened.map { now - $0 >= Self.doubleTap } ?? true
    }

    func open() {
        folding?.cancel()
        guard !isOpen, !content.names.isEmpty else { return }
        lower()
        closeFolders()
        endHint()
        isUnfolded = false
        let row = row
        scroll.limit = row.limit
        scroll.jump(to: row.centring(content.current))
        opened = .now
        withAnimation(Self.foldAnimation) { isOpen = true }
    }

    func fold() {
        lower()
        closeFolders()
        folding?.cancel()
        guard isOpen else { return }
        drag = nil
        withAnimation(Self.foldAnimation) {
            isOpen = false
            slide = nil
        }
    }

    /// Folds once the Space picked has been seen in the row, or (`lingers`) its accounts
    /// could be picked from.
    func foldSoon(lingers: Bool = false) {
        folding?.cancel()
        guard isOpen else { return }
        folding = Task { [weak self] in
            try? await Task.sleep(for: lingers ? .seconds(2.5) : .milliseconds(400))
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
            isUnfolded = false
            // Its accounts come with it (`update`).
            content.stops = 1
            content.stop = 0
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

    // MARK: The accounts

    var column: AccountColumn {
        AccountColumn(stops: content.stops, name: content.accountName, container: content.width, above: content.above)
    }

    /// Brings the accounts up out of the round button: held, or under a finger going up.
    func rise() {
        guard content.stops > 1, !isOpen, !isChoosing, !isBrowsing, isShown else { return }
        endHint()
        marked = content.stop
        ticks += 1
        withAnimation(Self.foldAnimation) { isChoosing = true }
    }

    /// Back into the button.
    func lower() {
        guard isChoosing else { return }
        if drag == .choose { drag = nil }
        withAnimation(Self.foldAnimation) { isChoosing = false }
    }

    /// The account at `stop` is the one shown, ahead of its mail.
    func choose(_ stop: Int) {
        guard (0..<content.stops).contains(stop) else { return lower() }
        withAnimation(Self.highlightAnimation) {
            content.stop = stop
            marked = stop
        }
        lower()
    }

    // MARK: The folders

    /// A finger that lifts sooner than this only wanted them up.
    static let quickLift: Duration = .milliseconds(350)

    /// Brings the folders up out of their button: tapped, held, or under a finger going up.
    func browse() {
        guard !isBrowsing, !isOpen, !isChoosing, isShown else { return }
        endHint()
        ticks += 1
        withAnimation(Self.foldAnimation) { isBrowsing = true }
    }

    /// The finger that brought them up is at `point` on the screen.
    func browsed(to point: CGPoint) {
        guard isBrowsing else { return }
        let under = spots.first { _, spot in
            spot.frame.contains(point) && (!spot.isLabel || labelsFrame.contains(point))
        }?.key
        guard var finger = browsing else {
            browsing = Browsing(first: under)
            return
        }
        if under != finger.first { finger.hasMoved = true }
        browsing = finger
        guard finger.hasMoved, under != markedFolder else { return }
        withAnimation(Self.highlightAnimation) { markedFolder = under }
        if under != nil { ticks += 1 }
    }

    /// It lifted: the folder it picked, if any. After a quick flick they stay up, to be tapped;
    /// away from them all, they go.
    func browseEnded(now: ContinuousClock.Instant = .now) -> ListChoice? {
        defer {
            browsing = nil
            withAnimation(Self.highlightAnimation) { markedFolder = nil }
        }
        guard isBrowsing, let finger = browsing, finger.hasMoved, now - finger.start > Self.quickLift else { return nil }
        let picked = markedFolder
        closeFolders()
        return picked
    }

    private func closeFolders() {
        // Also after a finger the system took away, which never lifts here.
        browsing = nil
        markedFolder = nil
        guard isBrowsing else { return }
        withAnimation(Self.foldAnimation) { isBrowsing = false }
    }

    /// Fades a piece of the bar and what rises from it into each other, the shrinking one last.
    static func panelFade(isUp: Bool) -> Animation? {
        isUp ? .easeOut(duration: 0.1) : .easeIn(duration: 0.14).delay(UIAccessibility.isReduceMotionEnabled ? 0 : 0.12)
    }

    /// The next account (1) or the one before (-1), round and round. The stop it shows now.
    func step(by step: Int) -> Int {
        let count = max(content.stops, 1)
        content.stop = ((content.stop + step) % count + count) % count
        return content.stop
    }

    /// An account picked in the open row, which folds once it has been seen.
    func pickStop(_ stop: Int) {
        guard (0..<content.stops).contains(stop) else { return }
        withAnimation(Self.highlightAnimation) { content.stop = stop }
        ticks += 1
        foldSoon(lingers: false)
    }

    /// Shows that the button can be held: it lifts twice, with words above the bar. False
    /// when there is nothing to choose, or something else is going on.
    @discardableResult
    func hint() -> Bool {
        guard content.stops > 1, isShown, !isOpen, !isChoosing, !isBrowsing, drag == nil, !isHinting else { return false }
        withAnimation(Self.highlightAnimation) { isHinting = true }
        hinting = Task { [weak self] in
            if !UIAccessibility.isReduceMotionEnabled {
                for lifts in [true, false, true, false] {
                    try? await Task.sleep(for: .milliseconds(420))
                    guard !Task.isCancelled else { return }
                    withAnimation(.smooth(duration: 0.4)) { self?.isLifted = lifts }
                }
            }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.endHint()
        }
        return true
    }

    private func endHint() {
        hinting?.cancel()
        hinting = nil
        guard isHinting else { return }
        withAnimation(Self.highlightAnimation) {
            isHinting = false
            isLifted = false
        }
    }

    // MARK: The finger

    /// A finger moved on the Spaces, now at `x` in the open row and `y` under the bar's top;
    /// `upright` when it went up or down rather than along.
    func dragged(x: CGFloat, y: CGFloat, upright: Bool = false) {
        if drag == nil {
            folding?.cancel()
            endHint()
            let kind = SpaceDrag(wasOpen: isOpen, scrolls: row.limit > 0, chooses: isChoosing || upright && content.stops > 1)
            drag = kind
            finger = CGPoint(x: x, y: y)
            scroll.hold()
            if kind == .slide {
                slide = SpaceSlide(current: content.current, wasOpen: isOpen)
                open()
                ticks += 1
                ticker.start()
            } else if kind == .choose {
                rise()
            }
        }
        let moved = finger.x - x
        finger = CGPoint(x: x, y: y)
        switch drag {
        case .scroll: scroll.drag(by: moved)
        case .slide: follow()
        case .choose: mark()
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
        case .choose:
            guard let marked else { return .cancel }
            return .stop(marked)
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
        case .choose: lower()
        }
    }

    /// The finger lifted without picking another Space: the row stays, on the one shown.
    func endSlide() {
        withAnimation(Self.highlightAnimation) { slide = nil }
        scroll.limit = row.limit
        reveal(content.current)
    }

    /// The finger's distance from the row's end by the screen's edge, where the button was.
    private var fromEdge: CGFloat { content.side == .left ? finger.x : geometry.spaces(1).width - finger.x }

    /// Marks the account under the finger.
    private func mark() {
        let under = column.stop(inside: fromEdge, y: finger.y)
        guard under != marked else { return }
        withAnimation(Self.highlightAnimation) { marked = under }
        if under != nil { ticks += 1 }
    }

    /// Finds what is under the finger.
    private func follow() {
        guard var moved = slide else { return }
        guard moved.move(to: row.target(x: finger.x, y: finger.y, scroll: scroll.offset), isOnButton: fromEdge < TabBarGeometry.height) else {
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
        // Not under the finger that only pressed the button.
        let push = slide?.hasLeftButton != true ? 0 : row.edgeSpeed(x: finger.x, scroll: scroll.offset)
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
            if !visible {
                fold()
                endHint()
            }
            withAnimation(Self.slideAnimation(visible: visible)) { isShown = visible }
        }
    }

    private func foldAtOnce() {
        folding?.cancel()
        isOpen = false
        isUnfolded = false
        slide = nil
        drag = nil
        isChoosing = false
        isBrowsing = false
        browsing = nil
        markedFolder = nil
        endHint()
    }

    // MARK: Motion

    /// The bar opening and folding. With Reduce Motion, at once.
    private static var foldAnimation: Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.36, dampingFraction: 0.72)
    }

    /// The accounts' panel over the open row: as tall as it is, a bounce would show.
    private static var unfoldAnimation: Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.34)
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
    /// The bar says which folder shows, so the page's title says whose mail it is.
    @Entry var barNamesFolder = false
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

    /// While the Spaces are open, or the accounts up, a tap on the page only folds them; a scroll is left to it.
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
            including: bar.isOpen || bar.isChoosing || bar.isBrowsing ? .all : .subviews
        )
    }
}
