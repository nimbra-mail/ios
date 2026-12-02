import SwiftUI
import UIKit

/// Shows and hides the system tab bar around a thread pushed in a tab: the bar slides down
/// past the screen edge as the thread opens (its action bar comes in with the page, at the
/// bar's place) and back up as the list returns, on a spring; a cross-fade with Reduce
/// Motion.
///
/// The thread does not hide it with `toolbarVisibility`: with that the system keeps the bar
/// invisible for the whole push or pop and only puts it back once the pop ends, so it
/// popped in. The thread says so with `slidesTabBarAway()` instead: the bar goes as the
/// thread starts to appear, and comes back as a pop away from it starts (for an edge swipe,
/// as the finger lifts on a swipe that goes through; a cancelled swipe leaves it hidden).
/// A thread in a sheet (Search's) leaves the bar alone.
///
/// The bar moves by its bounds' origin, never its `transform`: UIKit lays the bar out by
/// its frame at times of its own (as a pop ends, as the bar minimizes or expands), and a
/// frame set under a transform puts the view off by that transform for good. A frame set
/// keeps the bounds' origin, so a layout mid-slide changes nothing, and the slide always
/// ends on UIKit's own frame.
enum TabBarSlide {
    /// About the length of the system pop.
    private static let showDuration: TimeInterval = 0.6
    /// Shorter, and past the edge with room to spare: the bar must be gone as the thread
    /// lands.
    private static let hideDuration: TimeInterval = 0.35
    private static let hideOvershoot: CGFloat = 40
    private static let fadeDuration: TimeInterval = 0.25

    static func set(visible: Bool, animated: Bool = true) {
        guard let tabs = tabBarController() else { return }
        // Already on its way there (the pop started it): left to finish.
        guard tabs.isTabBarHidden == visible else { return }
        let tabBar = tabs.tabBar
        // Turned back halfway: goes back from where it is.
        let current = Slide.current != nil ? tabBar.slideOffset : nil
        Slide.current?.stop()
        tabBar.slideOffset = 0
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if visible {
            show(tabs, from: current, animated: animated, reduceMotion: reduceMotion)
        } else {
            hide(tabs, animated: animated, reduceMotion: reduceMotion)
        }
    }

    private static func show(_ tabs: UITabBarController, from current: CGFloat?, animated: Bool, reduceMotion: Bool) {
        let tabBar = tabs.tabBar
        tabs.setTabBarHidden(false, animated: false)
        guard animated else { return }
        if reduceMotion {
            // A cross-dissolve, not alpha: the Liquid Glass platter ignores alpha and would
            // stay behind as an empty pill.
            tabBar.isHidden = true
            UIView.transition(with: tabBar, duration: fadeDuration, options: .transitionCrossDissolve) {
                tabBar.isHidden = false
            }
            return
        }
        // From below the screen edge, so no frame shows it in place.
        Slide.run(tabBar, from: current ?? offscreenDistance(tabBar), to: 0, duration: showDuration) {}
    }

    private static func hide(_ tabs: UITabBarController, animated: Bool, reduceMotion: Bool) {
        let tabBar = tabs.tabBar
        // The thread lays out without the bar from its first frame (its action bar takes
        // the bar's place), so the bar is hidden at once, then shown again where it was to
        // slide away. Not a snapshot: one drops the Liquid Glass platter.
        let shown = tabBar.frame.minY
        tabs.setTabBarHidden(true, animated: false)
        // A tab not on screen yet (switched to with its thread open) is put on screen by
        // UIKit only after this: the bar goes at once.
        let onScreen = tabs.selectedViewController?.viewIfLoaded?.window != nil
        guard animated, onScreen else { return }
        let lift = shown - tabBar.frame.minY
        tabBar.isHidden = false
        tabBar.alpha = 1
        let done = {
            tabBar.slideOffset = 0
            // Unless the bar came back meanwhile.
            if tabs.isTabBarHidden {
                tabBar.isHidden = true
                tabBar.alpha = 0
            }
        }
        if reduceMotion {
            tabBar.slideOffset = lift
            UIView.transition(with: tabBar, duration: fadeDuration, options: .transitionCrossDissolve) {
                tabBar.isHidden = true
            } completion: { _ in done() }
        } else {
            Slide.run(tabBar, from: lift, to: lift + offscreenDistance(tabBar) + hideOvershoot, duration: hideDuration, completion: done)
        }
    }

    /// How far down the bar goes to be just below the screen edge, its shadow included: no
    /// further, so it shows from the slide's start.
    private static func offscreenDistance(_ tabBar: UITabBar) -> CGFloat {
        guard let window = tabBar.window else { return tabBar.bounds.height + 40 }
        return window.bounds.maxY - tabBar.convert(tabBar.bounds, to: window).minY + 8
    }

    static func tabBarController() -> UITabBarController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for window in windows where window.isKeyWindow {
            if let found = find(in: window.rootViewController) { return found }
        }
        return nil
    }

    private static func find(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let found = find(in: child) { return found }
        }
        return nil
    }

    /// `navigation` is the stack of the tab on screen (not a sheet's, not another tab's).
    fileprivate static func isSelectedTab(_ navigation: UINavigationController) -> Bool {
        tabBarController()?.selectedViewController?.isAncestor(of: navigation) == true
    }

    /// Moves the bar frame by frame on a critically damped spring. The Liquid Glass bar
    /// draws from the view's current values, not from a running Core Animation animation:
    /// a `UIView.animate` leaves it standing still.
    private final class Slide: NSObject {
        static var current: Slide?

        private let view: UIView
        private let from: CGFloat
        private let to: CGFloat
        private let duration: TimeInterval
        private let completion: () -> Void
        private var link: CADisplayLink?
        private var start: CFTimeInterval?

        private init(view: UIView, from: CGFloat, to: CGFloat, duration: TimeInterval, completion: @escaping () -> Void) {
            self.view = view
            self.from = from
            self.to = to
            self.duration = duration
            self.completion = completion
        }

        static func run(_ view: UIView, from: CGFloat, to: CGFloat, duration: TimeInterval, completion: @escaping () -> Void) {
            let slide = Slide(view: view, from: from, to: to, duration: duration, completion: completion)
            view.slideOffset = from
            let link = CADisplayLink(target: slide, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            slide.link = link
            current = slide
        }

        /// Ends where it stands, without the completion.
        func stop() {
            link?.invalidate()
            link = nil
            if Slide.current === self { Slide.current = nil }
        }

        @objc private func step(_ link: CADisplayLink) {
            let start = start ?? link.timestamp
            self.start = start
            let t = min(1, (link.targetTimestamp - start) / duration)
            // 1 − (1 + ωt)·e^(−ωt): no overshoot, settled by t = 1.
            let omega = 8.0
            let progress = t >= 1 ? 1 : 1 - (1 + omega * t) * exp(-omega * t)
            view.slideOffset = from + (to - from) * progress
            if t >= 1 {
                stop()
                completion()
            }
        }
    }

    /// Starts the bar as a pop away from a thread starts. Sits in front of SwiftUI's own
    /// navigation delegate and hands every call on.
    fileprivate final class PopWatch: NSObject, UINavigationControllerDelegate {
        private weak var original: UINavigationControllerDelegate?
        private static var key: UInt8 = 0

        static func install(on navigation: UINavigationController) {
            if navigation.delegate is PopWatch { return }
            let watch = PopWatch()
            watch.original = navigation.delegate
            // The delegate is weak: the stack keeps its watch.
            objc_setAssociatedObject(navigation, &key, watch, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            navigation.delegate = watch
        }

        func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
            original?.navigationController?(navigationController, willShow: viewController, animated: animated)
            // Only a pop, whose page is already off the stack, to a page that keeps the bar.
            guard let coordinator = navigationController.transitionCoordinator,
                  let leaving = coordinator.viewController(forKey: .from),
                  !navigationController.viewControllers.contains(leaving),
                  !TabBarHider.hides(viewController),
                  TabBarSlide.isSelectedTab(navigationController)
            else { return }
            if coordinator.isInteractive {
                coordinator.notifyWhenInteractionChanges { context in
                    if !context.isCancelled { TabBarSlide.set(visible: true) }
                }
            } else {
                TabBarSlide.set(visible: true)
            }
        }

        // UIKit asks these from the main thread; the delegate is only touched there.
        nonisolated override func responds(to selector: Selector!) -> Bool {
            MainActor.assumeIsolated {
                super.responds(to: selector) || (original?.responds(to: selector) ?? false)
            }
        }

        nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
            let target = MainActor.assumeIsolated { () -> ForwardTarget in
                ForwardTarget(object: original?.responds(to: selector) == true ? original : nil)
            }
            return target.object
        }
    }
}

extension View {
    /// The tab bar steps aside while this page is up in a tab (see `TabBarSlide`).
    func slidesTabBarAway() -> some View {
        modifier(TabBarSlideAway())
    }
}

extension EnvironmentValues {
    /// The tab bar stays while a thread is up: beside the list on an iPhone Duo's open
    /// portrait, where the bar runs under both.
    @Entry var keepsTabBar = false
}

private struct TabBarSlideAway: ViewModifier {
    @Environment(\.keepsTabBar) private var keepsTabBar

    func body(content: Content) -> some View {
        content.background { if !keepsTabBar { TabBarHider() } }
    }
}

/// Hides the tab bar as its page starts to appear in the tab on screen, and shows it again
/// once the page has left (popped, or its tab switched away from). A child controller of
/// the page's, so UIKit hands it the page's appearance calls.
private struct TabBarHider: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    /// `controller` holds a page that hides the bar.
    static func hides(_ controller: UIViewController) -> Bool {
        controller.children.contains { $0 is Controller || hides($0) }
    }

    final class Controller: UIViewController {
        private weak var navigation: UINavigationController?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigation = stackChild(of: self)?.parent as? UINavigationController
            guard let navigation, TabBarSlide.isSelectedTab(navigation) else { return }
            TabBarSlide.PopWatch.install(on: navigation)
            // Animated with a push; at once when the app opens on the thread.
            let moving = navigation.transitionCoordinator ?? stackChild(of: self)?.transitionCoordinator
            TabBarSlide.set(visible: false, animated: moving?.isAnimated ?? animated)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard let navigation, let tabs = TabBarSlide.tabBarController(), tabs.isTabBarHidden else { return }
            if !TabBarSlide.isSelectedTab(navigation) {
                // Another tab is on screen, with this thread still open in its own.
                if let selected = tabs.selectedViewController, !TabBarHider.hidesTop(in: selected) {
                    TabBarSlide.set(visible: true)
                }
            } else if let top = navigation.topViewController, !TabBarHider.hides(top) {
                // Popped: the pop has shown it already, unless the stack went back without
                // the delegate's call (a path set to fewer pages).
                TabBarSlide.set(visible: true)
            }
        }
    }

    /// The top page of `tab`'s stack hides the bar.
    private static func hidesTop(in tab: UIViewController) -> Bool {
        guard let navigation = firstNavigation(in: tab), let top = navigation.topViewController else { return false }
        return hides(top)
    }

    private static func firstNavigation(in controller: UIViewController) -> UINavigationController? {
        if let navigation = controller as? UINavigationController { return navigation }
        for child in controller.children {
            if let found = firstNavigation(in: child) { return found }
        }
        return nil
    }
}

private extension UIView {
    /// How far down the view draws from its frame: its bounds' origin, which UIKit's frame
    /// and center sets leave alone (see `TabBarSlide`).
    var slideOffset: CGFloat {
        get { -bounds.origin.y }
        set { bounds.origin.y = -newValue }
    }
}

private extension UIViewController {
    func isAncestor(of controller: UIViewController) -> Bool {
        var current: UIViewController? = controller
        while let candidate = current {
            if candidate === self { return true }
            current = candidate.parent
        }
        return false
    }
}

/// Carries the forwarding target out of the main-actor block; it is used on the main
/// thread, where UIKit asked for it.
nonisolated private struct ForwardTarget: @unchecked Sendable {
    let object: AnyObject?
}
