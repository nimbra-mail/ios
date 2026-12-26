import SwiftUI
import UIKit

extension View {
    /// The phone's bar steps aside while this page is up in a tab (`PhoneTabBar.set`): it
    /// goes as the page starts to appear, and comes back as a pop away from it starts (for
    /// an edge swipe, as the finger lifts on a swipe that goes through; a cancelled swipe
    /// leaves it hidden). The page's own action bar comes and goes with the page, at the
    /// bar's place.
    ///
    /// A thread in a sheet (Search's), or beside the list on an iPhone Duo, leaves the bar
    /// alone.
    func slidesTabBarAway() -> some View {
        modifier(TabBarSlideAway())
    }
}

private struct TabBarSlideAway: ViewModifier {
    @Environment(\.phoneTabBar) private var bar

    func body(content: Content) -> some View {
        content.background {
            if let bar { TabBarHider(bar: bar) }
        }
    }
}

/// Hides the bar as its page starts to appear in the tab on screen, and shows it again once
/// the page has left (popped, or its tab switched away from). A child controller of the
/// page's, so UIKit hands it the page's appearance calls: the stack's path only changes
/// once a swipe back has ended.
private struct TabBarHider: UIViewControllerRepresentable {
    let bar: PhoneTabBar

    func makeUIViewController(context: Context) -> Controller { Controller(bar: bar) }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    /// `controller` holds a page that hides the bar.
    static func hides(_ controller: UIViewController) -> Bool {
        controller.children.contains { $0 is Controller || hides($0) }
    }

    final class Controller: UIViewController {
        private let bar: PhoneTabBar
        private weak var navigation: UINavigationController?

        init(bar: PhoneTabBar) {
            self.bar = bar
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Made in code") }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigation = stackChild(of: self)?.parent as? UINavigationController
            guard let navigation, TabBarSlide.isSelectedTab(navigation) else { return }
            PopWatch.install(on: navigation, bar: bar)
            // Animated with a push; at once when the app opens on the thread.
            let moving = navigation.transitionCoordinator ?? stackChild(of: self)?.transitionCoordinator
            bar.set(visible: false, animated: moving?.isAnimated ?? animated)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard let navigation, let tabs = TabBarSlide.tabBarController(), !bar.willBeShown else { return }
            if !TabBarSlide.isSelectedTab(navigation) {
                // Another tab is on screen, with this thread still open in its own.
                if let selected = tabs.selectedViewController, !TabBarHider.hidesTop(in: selected) {
                    bar.set(visible: true)
                }
            } else if let top = navigation.topViewController, !TabBarHider.hides(top) {
                // Popped: the pop has shown it already, unless the stack went back without
                // the delegate's call (a path set to fewer pages).
                bar.set(visible: true)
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

/// Starts the bar as a pop away from a thread starts. Sits in front of SwiftUI's own
/// navigation delegate and hands every call on.
private final class PopWatch: NSObject, UINavigationControllerDelegate {
    private weak var original: UINavigationControllerDelegate?
    private weak var bar: PhoneTabBar?
    private static var key: UInt8 = 0

    static func install(on navigation: UINavigationController, bar: PhoneTabBar) {
        if let watch = navigation.delegate as? PopWatch {
            watch.bar = bar
            return
        }
        let watch = PopWatch()
        watch.original = navigation.delegate
        watch.bar = bar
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
            let bar = bar
            coordinator.notifyWhenInteractionChanges { context in
                if !context.isCancelled { bar?.set(visible: true) }
            }
        } else {
            bar?.set(visible: true)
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

/// Carries the forwarding target out of the main-actor block; it is used on the main
/// thread, where UIKit asked for it.
nonisolated private struct ForwardTarget: @unchecked Sendable {
    let object: AnyObject?
}
