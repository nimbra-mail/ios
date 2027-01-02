import SwiftUI
import UIKit

/// The signed-in app, laid out for the window's width (`AppLayout`): the tabs on an iPhone,
/// the full-width mailbox or reader on an upright iPhone Duo, and the split layouts on
/// wider windows.
struct AdaptiveRoot: View {
    @Environment(AppModel.self) private var app
    @State private var window: Window?
    /// Search's toasts, shown over a thread opened from it (the tabs' host is under the sheet).
    @State private var searchToasts = ThreadToastHost()
    @State private var navigation = MailboxNavigation(
        tab: DemoLaunch.string("Tab") == "mailboxes" ? .mailboxes : .inbox,
        inboxThread: DemoLaunch.string("Open").map { MailThread.ID(account: SampleData.work.id, thread: $0) }
    )

    var body: some View {
        @Bindable var app = app
        Group {
            if let window {
                switch AppLayout(width: window.width) {
                case .compact: MainTabView(navigation: $navigation)
                case .duo:
                    if DuoPosture.usesSinglePanePortrait(window: window.size, isPhone: UIDevice.current.userInterfaceIdiom == .phone) {
                        MainTabView(navigation: $navigation, usesFloatingSidebar: true)
                            .environment(\.horizontalSizeClass, .compact)
                    } else {
                        DuoSplitView(navigation: $navigation)
                    }
                case .regular: RegularSplitView(navigation: $navigation)
                }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        // Show all, under the Starred section: the Starred mailbox.
        .onChange(of: app.requestedList) { _, list in
            guard let list else { return }
            app.requestedList = nil
            app.endSelecting()
            navigation.list = list
        }
        // Left, the Starred list lists everything again.
        .onChange(of: navigation.mailbox) { _, mailbox in
            if mailbox != app.unreadStarred { app.unreadStarred = nil }
        }
        // Search is an app-wide action, even with an empty inbox or when the layout changes.
        // Its own toast host: a thread opened from it shows the toast (Undo send) over its
        // action bar, as one opened in the tabs does (`ThreadToastHost`).
        .sheet(isPresented: $app.isSearching) {
            SearchView()
                .environment(\.threadToastHost, searchToasts)
                .environment(\.threadActionsAreCompact, (window?.width ?? .infinity) < FloatingChrome.narrowWidth)
        }
        .environment(\.usesDuoSideReaderToolbar, window.map {
            DuoPosture.usesVerticalReaderToolbar(
                window: CGSize(width: $0.width, height: $0.height), sideInset: $0.sideInset,
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        .environment(\.showsDuoInboxListActions, window.map {
            DuoPosture.isUnfoldedPhone(
                window: CGSize(width: $0.width, height: $0.height),
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        // The Duo can put its status indicators beside the content, leaving no top inset.
        // The Duo's tab and navigation stacks can lay their bars at the window's top
        // despite added safe-area padding. Reserve real layout space for the missing inset.
        .padding(.top, max(0, FloatingChrome.margin - (window?.topInset ?? FloatingChrome.margin)))
        .background(Color.bgList.ignoresSafeArea())
        .onGeometryChange(for: Window.self) { proxy in
            Window(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
                sideInset: max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing),
                topInset: proxy.safeAreaInsets.top
            )
        } action: { measured in
            // On the first regular-width layout, restore the account scope as before.
            if window == nil {
                let portrait = DuoPosture.usesSinglePanePortrait(window: measured.size, isPhone: UIDevice.current.userInterfaceIdiom == .phone)
                if (AppLayout(width: measured.width) == .regular || portrait), app.showsEveryAccount {
                    navigation.list = .listing(.allInboxes)
                } else if portrait {
                    app.inboxMergesAccounts = true
                }
            }
            // Another layout takes over: it opens the thread that was on screen.
            if let window, AppLayout(width: window.width) != AppLayout(width: measured.width),
               let stepped = app.steppedThread, navigation.readerThread == stepped.from {
                navigation.readerThread = stepped.to
            }
            window = measured
        }
    }

    private nonisolated struct Window: Equatable, Sendable {
        let width: CGFloat
        let height: CGFloat
        let sideInset: CGFloat
        let topInset: CGFloat
        var size: CGSize { CGSize(width: width, height: height) }
    }
}
