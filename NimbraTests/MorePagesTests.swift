import NimbraCore
import SwiftUI
import Testing
import UIKit
@testable import Nimbra

/// The inbox's rows on screen, scrolled for real, on the fake engine: which pages they ask for.
@MainActor
struct MorePagesTests {
    @Test func eachScrollToTheEndBringsOnePageUntilTheLast() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let inbox = ListingKey(account: "i1", mailbox: .inbox)
        func rows(_ page: Int) -> [NimbraCore.ThreadRow] {
            (0..<40).map { Fixture.row("p\(page)-\($0)", at: 1_800_000_000 - Int64(page * 100 + $0)) }
        }
        engine.state.withLock { state in
            state.fresh[inbox] = ThreadPage(threads: rows(1), nextPage: "p2")
            state.more[inbox] = ThreadPage(threads: rows(2), nextPage: "p3")
        }
        let app = Fixture.app(engine)
        await app.start()

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: List(app: app).environment(app))
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        // At the top, nothing is asked for.
        #expect(asked(engine) == [])

        try await scrollToEnd(window)
        #expect(await eventually { asked(engine) == ["loadMore p2"] && app.inboxListing?.nextPage == "p3" })
        // And no further page by itself.
        try await Task.sleep(for: .milliseconds(600))
        #expect(asked(engine) == ["loadMore p2"])
        engine.state.withLock { $0.more[inbox] = ThreadPage(threads: rows(3), nextPage: nil) }
        try await scrollToEnd(window)
        #expect(await eventually { app.inboxListing?.nextPage == nil })
        #expect(asked(engine) == ["loadMore p2", "loadMore p3"])
        #expect(app.inboxThreads.count == 120)
    }

    /// The inbox's own nesting: its sections in a plain stack.
    private struct List: View {
        let app: AppModel

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ThreadSections(threads: app.inboxThreads, more: app.inboxKey)
                }
            }
        }
    }

    private func asked(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { $0.hasPrefix("loadMore") }
    }

    /// The end moves as lazy rows are measured: a few goes reach it.
    private func scrollToEnd(_ window: UIWindow) async throws {
        let scroll = try #require(Self.scrollView(in: window))
        let page = scroll.contentSize.height
        for _ in 0..<6 {
            guard scroll.contentSize.height < page * 1.5 else { return }
            scroll.contentOffset.y = max(0, scroll.contentSize.height - scroll.bounds.height)
            try await Task.sleep(for: .milliseconds(120))
        }
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}
