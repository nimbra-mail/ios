import SwiftUI
import UIKit

/// Shows and hides the system tab bar on the layouts that have it (`DuoSplitView`), around a
/// selection's actions, which take its place: the bar slides down past the screen edge and
/// back up on a spring; a cross-fade with Reduce Motion. The phone has a bar of its own
/// (`PhoneTabBar`).
///
/// The bar moves by its bounds' origin, never its `transform`: UIKit lays the bar out by
/// its frame at times of its own (as it minimizes or expands), and a frame set under a
/// transform puts the view off by that transform for good. A frame set keeps the bounds'
/// origin, so a layout mid-slide changes nothing, and the slide always ends on UIKit's own
/// frame.
enum TabBarSlide {
    private static let showDuration: TimeInterval = 0.6
    /// Shorter, and past the edge with room to spare.
    private static let hideDuration: TimeInterval = 0.35
    private static let hideOvershoot: CGFloat = 40
    private static let fadeDuration: TimeInterval = 0.25

    static func set(visible: Bool, animated: Bool = true) {
        guard let tabs = tabBarController() else { return }
        // Already on its way there: left to finish.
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
        // The page lays out without the bar from the first frame (the actions take the
        // bar's place), so the bar is hidden at once, then shown again where it was to
        // slide away. Not a snapshot: one drops the Liquid Glass platter.
        let shown = tabBar.frame.minY
        tabs.setTabBarHidden(true, animated: false)
        // A tab not on screen yet is put on screen by UIKit only after this: the bar goes
        // at once.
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
            if let found = tabBarController(in: window) { return found }
        }
        return nil
    }

    static func tabBarController(in window: UIWindow) -> UITabBarController? {
        find(in: window.rootViewController)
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
    static func isSelectedTab(_ navigation: UINavigationController) -> Bool {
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
