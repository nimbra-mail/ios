#if DEBUG
import SwiftUI

/// Debug builds lay the app out at an iPhone Duo's sizes inside a larger window (an iPad
/// simulator), for comparing with the Figma frames: `-DuoFrame cover`, `landscape`,
/// `portrait`, or `split-left-portrait` (`-right-`, `-landscape`) for a Split View half. The frame gets the safe areas the
/// Figma frames draw (the status column or corner, the home indicator), and the crease
/// is drawn as the frames' guide.
struct DuoHarness: View {
    let frame: Frame
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { proxy in
            let window = proxy.size
            // Laid out at the Duo's size, then scaled to fit the simulator's screen.
            let scale = min(1, window.width / frame.size.width, (window.height - 2 * Self.clearance) / frame.size.height)
            ZStack {
                Color.black
                // In a hosting controller of its own, so UIKit's bars (the tab bar, a
                // thread's actions) get the frame's safe areas too.
                SafeAreaHost(insets: frame.insets, content: screen.environment(app))
                    .frame(width: frame.size.width, height: frame.size.height)
                    .clipped()
                    .overlay { crease }
                    .scaleEffect(scale)
            }
            .frame(width: window.width, height: window.height)
        }
        // The simulator's own status bar would show over the frame.
        .statusBarHidden()
        // The whole screen: the frame's own safe areas are the Duo's, not the simulator's.
        .ignoresSafeArea()
        .task {
            await app.start()
            // `-DuoSplit social`: an empty category, for 07 · Inbox zero.
            if let split = SplitCategory.allCases.first(where: { "\($0)" == DemoLaunch.string("DuoSplit") }) {
                app.split = split
                if let key = app.inboxKey { await app.refresh(key) }
            }
            // `-DuoEmpty YES`: the whole Inbox empty, for 07 · Inbox zero as the frames
            // draw it.
            if DemoLaunch.bool("DuoEmpty"), let key = app.inboxKey {
                app.listings[key] = Listing(isFresh: true)
            }
        }
        // The composer, as `RootView` presents it.
        .sheet(item: Bindable(app).presentedComposer) { composer in
            ComposeView(composer: composer)
        }
        .appliesAppearance()
        .tintsWindows()
    }

    @ViewBuilder
    private var screen: some View {
        switch app.phase {
        case .launching: Color.bgList
        case .welcome: WelcomeView()
        case .signedIn:
            if DuoPosture(window: frame.size) != nil {
                DuoSplitView()
            } else {
                MainTabView()
            }
        }
    }

    /// The Duo's safe areas, whatever part of the simulator's own the scaled frame
    /// overlaps: what the window gives is taken back out of the controller's additional
    /// insets.
    private struct SafeAreaHost<Content: View>: UIViewControllerRepresentable {
        let insets: EdgeInsets
        let content: Content

        func makeUIViewController(context: Context) -> Controller {
            let controller = Controller(rootView: content)
            controller.view.backgroundColor = .clear
            return controller
        }

        func updateUIViewController(_ controller: Controller, context: Context) {
            controller.rootView = content
            controller.wanted = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        }

        final class Controller: UIHostingController<Content> {
            var wanted = UIEdgeInsets.zero {
                didSet { adjust() }
            }

            override func viewSafeAreaInsetsDidChange() {
                super.viewSafeAreaInsetsDidChange()
                adjust()
            }

            private func adjust() {
                let total = view.safeAreaInsets, added = additionalSafeAreaInsets
                let inherited = UIEdgeInsets(top: total.top - added.top, left: total.left - added.left, bottom: total.bottom - added.bottom, right: total.right - added.right)
                let next = UIEdgeInsets(top: wanted.top - inherited.top, left: wanted.left - inherited.left, bottom: wanted.bottom - inherited.bottom, right: wanted.right - inherited.right)
                if next != added { additionalSafeAreaInsets = next }
            }
        }
    }

    /// The Figma frames' crease guide: a dashed line across the screen's middle.
    @ViewBuilder
    private var crease: some View {
        if let posture = DuoPosture(window: frame.size), DemoLaunch.string("DuoCrease") != "off" {
            Path { path in
                switch posture {
                case .landscape:
                    path.move(to: CGPoint(x: frame.size.width / 2, y: 0))
                    path.addLine(to: CGPoint(x: frame.size.width / 2, y: frame.size.height))
                case .portrait:
                    path.move(to: CGPoint(x: 0, y: frame.size.height / 2))
                    path.addLine(to: CGPoint(x: frame.size.width, y: frame.size.height / 2))
                }
            }
            .stroke(Color.accentRose.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .allowsHitTesting(false)
        }
    }

    /// Kept off the simulator's own status bar and home indicator, whose safe areas
    /// would add to the frame's.
    private static let clearance: CGFloat = 70

    enum Frame: String {
        case cover, landscape, portrait
        case splitLeftPortrait = "split-left-portrait"
        case splitRightPortrait = "split-right-portrait"
        case splitLeftLandscape = "split-left-landscape"
        case splitRightLandscape = "split-right-landscape"

        /// The Figma frame's (or its Nimbra pane's) size.
        var size: CGSize {
            switch self {
            case .cover: CGSize(width: 466, height: 678)
            case .landscape: CGSize(width: 890, height: 626)
            case .portrait: CGSize(width: 626, height: 890)
            case .splitLeftPortrait, .splitRightPortrait: CGSize(width: 309, height: 890)
            case .splitLeftLandscape, .splitRightLandscape: CGSize(width: 441, height: 626)
            }
        }

        /// Where the system draws: the status column on the cover's and the open
        /// landscape's trailing side (a right-hand Split View half's too), the status bar
        /// over a right-hand half in portrait, the home indicator at the bottom.
        var insets: EdgeInsets {
            switch self {
            case .cover, .landscape, .splitRightLandscape: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 72)
            case .splitRightPortrait: EdgeInsets(top: 51, leading: 0, bottom: 34, trailing: 0)
            case .portrait, .splitLeftPortrait, .splitLeftLandscape: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)
            }
        }

        static var atLaunch: Frame? {
            DemoLaunch.string("DuoFrame").flatMap(Frame.init(rawValue:))
        }
    }
}
#endif
