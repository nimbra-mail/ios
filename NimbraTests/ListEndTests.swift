import NimbraCore
import SwiftUI
import Testing
import UIKit
@testable import Nimbra

/// When the foot of a list loads the next page, on a screen of the test's own.
@MainActor
struct ListEndTests {
    /// A list of 50 conversations a page, its server never out of pages. `senders`: how many
    /// people a page is from; nil: each from someone new.
    private func started(_ mailbox: NimbraCore.Mailbox, senders: Int?) async -> (AppModel, FakeEngine, ListingKey) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let key = ListingKey(account: "g1", mailbox: mailbox)
        let pages = (0..<20).map { page in
            ThreadPage(threads: (0..<50).map { index in
                let sender = senders.map { "s\(index % $0)" } ?? "p\(page)-\(index)"
                return Fixture.row("\(page)-\(index)", at: Int64(10000 - page * 50 - index), from: "\(sender)@example.com")
            }, nextPage: "\(page + 1)")
        }
        engine.state.withLock { state in
            state.cached[key] = pages[0].threads
            state.fresh[key] = pages[0]
            for page in 1..<20 { state.morePages["\(page)"] = pages[page] }
            state.preferences.groupBySender = true
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.show(key)
        return (app, engine, key)
    }

    private func shown(_ view: some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        return window
    }

    private func pagesAsked(_ engine: FakeEngine) -> Int {
        engine.calls.count { $0.hasPrefix("loadMore ") }
    }

    /// Time for a screen to draw, and to ask for what it would.
    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(700))
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    private func scrollToEnd(_ window: UIWindow) throws {
        let scroll = try #require(scrollView(in: window))
        scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom), animated: false)
    }

    @Test(arguments: [NimbraCore.Mailbox.inbox, .trash]) func eachScrollToTheEndLoadsOnAndNoFurther(_ mailbox: NimbraCore.Mailbox) async throws {
        let (app, engine, key) = await started(mailbox, senders: nil)
        let list = mailbox == .inbox
            ? AnyView(InboxList(showsChips: false, showsInboxZero: false, pulled: .constant(0)))
            : AnyView(NavigationStack { MailboxListView(key: key) })
        let window = try shown(list.environment(app))
        defer { window.isHidden = true }
        try await settle()
        #expect(pagesAsked(engine) == 0)
        var before = 0
        // Ten ends: a change missed as one leaves the screen shows only at some of them.
        for _ in 0..<10 {
            for _ in 0..<5 where pagesAsked(engine) == before {
                try scrollToEnd(window)
                try await settle()
            }
            #expect(pagesAsked(engine) == before + 1)
            before = pagesAsked(engine)
        }
    }

    /// The Inbox without groups under the Unread filter, scrolled to its end: page 0 unread,
    /// then pages of `size` read ones up to page `unread`.
    private func unreadScrolledToTheEnd(size: Int, unread: Int?) async throws -> (FakeEngine, UIWindow) {
        let (app, engine, key) = await started(.inbox, senders: nil)
        engine.state.withLock { state in
            func rows(_ page: Int, _ count: Int, unread: Bool) -> [NimbraCore.ThreadRow] {
                (0..<count).map { Fixture.row("\(page)-\($0)", unread: unread, at: Int64(100_000 - page * 1000 - $0)) }
            }
            state.cached[key] = rows(0, 50, unread: true)
            state.fresh[key]?.threads = rows(0, 50, unread: true)
            for page in 1..<20 { state.morePages["\(page)"]?.threads = rows(page, size, unread: page == unread) }
        }
        app.preferences.groupBySender = false
        await app.refresh(key)
        app.inboxFilter = .unread
        let window = try shown(InboxList(showsChips: false, showsInboxZero: false, pulled: .constant(0)).environment(app))
        try await settle()
        for _ in 0..<5 where pagesAsked(engine) == 0 {
            try scrollToEnd(window)
            try await settle()
        }
        for _ in 0..<3 { try await settle() }
        return (engine, window)
    }

    /// Pages of read mail add no row: the list goes on by itself to the page that does.
    @Test func withoutGroupsAPageTheFilterHidesIsNotTheLast() async throws {
        let (engine, window) = try await unreadScrolledToTheEnd(size: 50, unread: 4)
        defer { window.isHidden = true }
        #expect(pagesAsked(engine) == 4)
    }

    /// With nothing unread further down, not all of the mailbox: one page past the 2000 loaded.
    @Test func pagesTheFilterHidesDoNotLoadTheWholeMailbox() async throws {
        let (engine, window) = try await unreadScrolledToTheEnd(size: 500, unread: nil)
        defer { window.isHidden = true }
        #expect(pagesAsked(engine) == 5)
    }

    @Test func aPageThatAllGoesIntoGroupsIsTheLastUntilAScroll() async throws {
        let (app, engine, key) = await started(.trash, senders: 25)
        let window = try shown(NavigationStack { MailboxListView(key: key) }.environment(app))
        defer { window.isHidden = true }
        try await settle()
        for _ in 0..<5 where pagesAsked(engine) == 0 {
            try scrollToEnd(window)
            try await settle()
        }
        try await settle()
        #expect(pagesAsked(engine) == 1)
        // A little up and back: the end stays on screen, as it would under a finger.
        let scroll = try #require(scrollView(in: window))
        scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentOffset.y - 10), animated: true)
        try await settle()
        #expect(pagesAsked(engine) == 2)
    }
}
