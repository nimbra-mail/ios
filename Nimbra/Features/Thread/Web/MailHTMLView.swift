import SwiftUI
import WebKit

/// A message's original HTML in a locked-down web view (`MailWebConfiguration`,
/// `MailDocument`, `MailNavigation`), as tall as the mail so it scrolls with the thread.
/// Tapped links go to `open` (the thread shows the address before leaving the app).
///
/// UIKit's `WKWebView` rather than SwiftUI's `WebView`: the mail view needs a content rule
/// list, scripts in a content world of their own, and the navigation type of each request.
struct MailHTMLView: View {
    let html: String
    let images: Bool
    let open: (URL) -> Void
    /// Once, when the mail has its height: the page can show it without a jump.
    var ready: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.mailTextScale) private var textScale
    @State private var height: CGFloat = 1

    var body: some View {
        let darken = colorScheme == .dark && app.readingOptions.darkEmails
        MailWebRepresentable(
            html: html, images: images, dark: colorScheme == .dark, darken: darken, textScale: textScale,
            fetch: { [app] url in await app.remoteImage(url) }, open: open, height: $height
        )
        .frame(height: height)
        .onChange(of: height > 1) { _, measured in
            if measured { ready() }
        }
        .accessibilityLabel(Text("Message"))
    }
}

/// The web view and its delegate.
private struct MailWebRepresentable: UIViewRepresentable {
    let html: String
    let images: Bool
    let dark: Bool
    let darken: Bool
    let textScale: CGFloat
    let fetch: (String) async -> Data?
    let open: (URL) -> Void
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(fetch: fetch)
    }

    func makeUIView(context: Context) -> MailWebView {
        let coordinator = context.coordinator
        let view = MailWebView(frame: .zero, configuration: MailWebConfiguration.make(images: coordinator.images))
        view.navigationDelegate = coordinator
        view.uiDelegate = coordinator
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = false
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        // It doesn't scroll (the thread does), so no indicator flashes while it is resized;
        // zoomed in, it pans and shows them (`scrollViewDidEndZooming`).
        view.scrollView.showsVerticalScrollIndicator = false
        view.scrollView.showsHorizontalScrollIndicator = false
        view.scrollView.delegate = coordinator
        view.isInspectable = false
        view.widthChanged = { [weak coordinator, weak view] in
            guard let coordinator, let view else { return }
            coordinator.remeasure(view)
        }
        coordinator.watch(view)
        return view
    }

    func updateUIView(_ view: MailWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.open = open
        coordinator.onHeight = { height = $0 }
        coordinator.show(Shown(html: html, images: images, dark: dark, darken: darken, textScale: textScale), in: view)
    }

    static func dismantleUIView(_ view: MailWebView, coordinator: Coordinator) {
        coordinator.stop(view)
    }

    /// What the view shows: a change loads the document again.
    struct Shown: Equatable {
        let html: String
        let images: Bool
        let dark: Bool
        let darken: Bool
        let textScale: CGFloat
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIScrollViewDelegate {
        let images: RemoteImageScheme
        var open: (URL) -> Void = { _ in }
        var onHeight: (CGFloat) -> Void = { _ in }
        private var shown: Shown?
        private var pendingLoads = 0
        private var loading: Task<Void, Never>?
        private var sizeWatch: NSKeyValueObservation?
        /// The document has loaded, so it can be measured.
        private var loaded = false
        private var measuring: Task<Void, Never>?

        init(fetch: @escaping (String) async -> Data?) {
            images = RemoteImageScheme(fetch: fetch)
        }

        /// Follows the document's height at its fitted zoom: the view does not scroll, the
        /// thread does. Zoomed in, it keeps that height and pans inside it: WebKit fits the
        /// mail to the width again whenever the view is resized, so following the zoomed
        /// height snapped every pinch back.
        func watch(_ view: WKWebView) {
            sizeWatch = view.scrollView.observe(\.contentSize, options: [.new]) { [weak self] scrollView, change in
                let height = change.newValue?.height ?? 0
                MainActor.assumeIsolated {
                    guard let self, height > 0 else { return }
                    let zoom = scrollView.zoomScale
                    let fitted = zoom > 0 ? height * scrollView.minimumZoomScale / zoom : height
                    self.onHeight(fitted.rounded(.up))
                }
            }
        }

        /// The document's own height at the view's new width. The scroll view's content is
        /// never shorter than the view, so the watch above can only grow it: a mail that was
        /// taller at another width (a 600 px newsletter scaled up across the fullscreen
        /// thread) would keep that height when the list comes back. Measured once the
        /// resize settles, in Nimbra's world, and scaled from CSS pixels to points.
        func remeasure(_ view: WKWebView) {
            measuring?.cancel()
            measuring = Task { [weak self, weak view] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, let view, self.loaded else { return }
                let scrollView = view.scrollView
                // Zoomed in, it keeps its height (see `watch`).
                guard scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01 else { return }
                let sizes = try? await view.evaluateJavaScript(Self.measure, in: nil, contentWorld: MailWebConfiguration.world)
                guard !Task.isCancelled, let sizes = sizes as? [Double], sizes.count == 2 else { return }
                let (document, viewport) = (sizes[0], sizes[1])
                guard document > 0, viewport > 0 else { return }
                let height = (CGFloat(document) * view.bounds.width / CGFloat(viewport)).rounded(.up)
                if height > 1 { self.onHeight(height) }
            }
        }

        /// The root's laid-out height (not the viewport's) and the viewport's width, in CSS
        /// pixels.
        private static let measure = """
            (() => {
              const box = document.documentElement.getBoundingClientRect();
              return [box.height, window.innerWidth];
            })()
            """

        func show(_ next: Shown, in view: WKWebView) {
            guard next != shown else { return }
            shown = next
            loaded = false
            measuring?.cancel()
            loading?.cancel()
            loading = Task { [weak self, weak view] in
                // Never mail without the rule list: it waits for it, and shows nothing
                // when it cannot be had.
                guard let rules = await MailContentRules.list(), !Task.isCancelled, let self, let view else { return }
                let controller = view.configuration.userContentController
                controller.removeAllContentRuleLists()
                controller.add(rules)
                MailWebConfiguration.install(on: controller, images: next.images, darken: next.darken, textScale: next.textScale)
                self.images.isAllowed = next.images
                view.overrideUserInterfaceStyle = next.dark ? .dark : .light
                // See-through while darkening, so the thread's page shows before the
                // mail's first paint; white otherwise, the page mail is written for.
                view.isOpaque = !next.darken
                view.backgroundColor = next.darken ? .clear : .white
                view.scrollView.backgroundColor = view.backgroundColor
                self.pendingLoads += 1
                view.loadHTMLString(MailDocument.html(next.html, images: next.images), baseURL: nil)
            }
        }

        func stop(_ view: WKWebView) {
            loading?.cancel()
            measuring?.cancel()
            sizeWatch = nil
            view.stopLoading()
            view.navigationDelegate = nil
            view.uiDelegate = nil
        }

        // MARK: WKNavigationDelegate

        /// The document's height once it has loaded, in case its size never changed after
        /// the first layout (the watch above only hears changes).
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            let scrollView = webView.scrollView
            let zoom = scrollView.zoomScale
            let height = scrollView.contentSize.height * (zoom > 0 ? scrollView.minimumZoomScale / zoom : 1)
            if height > 1 { onHeight(height.rounded(.up)) }
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
            preferences: WKWebpagePreferences
        ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
            preferences.allowsContentJavaScript = false
            let decision = MailNavigation.decide(
                action.request.url, tapped: action.navigationType == .linkActivated,
                mainFrame: action.targetFrame?.isMainFrame ?? false, pendingLoads: pendingLoads
            )
            switch decision {
            case .load:
                pendingLoads -= 1
                return (.allow, preferences)
            case .open(let url):
                open(url)
                return (.cancel, preferences)
            case .cancel:
                return (.cancel, preferences)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            // Never a download, and only the document Nimbra handed it.
            response.canShowMIMEType && response.isForMainFrame ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.cancel { _ in }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // Shown again from the start.
            let last = shown
            shown = nil
            if let last { show(last, in: webView) }
        }

        // MARK: Zoom

        /// Zoomed in, the mail pans inside its place; back at its fitted size, it is still
        /// again and the thread scrolls over it.
        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            let zoomed = scale > scrollView.minimumZoomScale + 0.01
            scrollView.isScrollEnabled = zoomed
            scrollView.showsVerticalScrollIndicator = zoomed
            scrollView.showsHorizontalScrollIndicator = zoomed
            if !zoomed { scrollView.setContentOffset(.zero, animated: true) }
        }

        // MARK: WKUIDelegate

        /// No pop-ups: `target="_blank"` links come here, and go where a tapped link goes.
        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if action.navigationType == .linkActivated, let url = action.request.url, MailNavigation.isFollowed(url) {
                open(url)
            }
            return nil
        }
    }
}

/// The mail's web view, saying when its width changes (the list hidden or shown beside the
/// thread, the iPad or iPhone turned), so the mail is measured again at it.
private final class MailWebView: WKWebView {
    var widthChanged: () -> Void = {}
    private var lastWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != lastWidth else { return }
        lastWidth = bounds.width
        widthChanged()
    }
}
