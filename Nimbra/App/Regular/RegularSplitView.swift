import SwiftUI

/// The iPad's layout (the regular width, `AppLayout.regular`): the floating sidebar, the
/// list and the thread (02 · Inbox), each column with its own bar.
///
/// - Landscape opens with the sidebar; hiding it leaves the list and a wider thread
///   (06 · Sidebar hidden).
/// - Portrait opens without it; Show sidebar floats it over the list and the thread, over a
///   scrim (06 · Sidebar shown · Portrait).
/// - In landscape, the thread's sidebar button (before Done) hides the sidebar and the list, and the
///   thread fills the screen on its own (03 · Thread), with Back to Inbox; so does a
///   notification.
/// - Inbox zero (07) has no thread column: the list's bar spans the screen and the sky
///   spreads behind the sidebar.
struct RegularSplitView: View {
    @Environment(AppModel.self) private var app
    /// The sidebar beside the list, in landscape.
    @State private var showsSidebar = true
    /// The sidebar floating over the list, in portrait.
    @State private var floatsSidebar = false
    @State private var list: ListChoice
    @State private var selection: MailThread.ID?
    @State private var isThreadFullScreen = RegularSplitView.fullScreenAtLaunch
    @State private var isLandscape = true

    init(list: ListChoice = .inbox) {
        _list = State(initialValue: list)
    }

    var body: some View {
        Group {
            if app.isInboxZero(list), !isThreadFullScreen {
                inboxZero
            } else {
                columns
            }
        }
        // The bars and the sidebar's glass a little lower than the status bar's text.
        .safeAreaPadding(.top, Self.topGap)
        .overlay { floatingSidebar }
        .onGeometryChange(for: Bool.self) { proxy in
            let insets = proxy.safeAreaInsets
            return proxy.size.width + insets.leading + insets.trailing > proxy.size.height + insets.top + insets.bottom
        } action: { landscape in
            // Landscape opens with the sidebar, portrait without; turning the iPad starts over.
            isLandscape = landscape
            showsSidebar = landscape
            floatsSidebar = false
        }
        // The first thread is shown at once, and another when the list changes under it.
        .onChange(of: app.threads(in: list).map(\.id), initial: true) { _, ids in
            if selection.map({ !ids.contains($0) }) ?? true { selection = ids.first }
        }
        .onChange(of: list) { _, _ in
            selection = app.threads(in: list).first?.id
            withAnimation(.smooth) { floatsSidebar = false }
        }
        // All inboxes picked again at Inbox zero: no list shows to bring it up to date.
        .task(id: list) {
            if case .listing(let key) = list, app.isInboxZero(list) { await app.refreshListing(key) }
        }
        // A tapped notification's thread fills the screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            selection = notified.id
            setFullScreen(true)
            app.notifiedThread = nil
        }
        // MARK: Sending
        // Notices (sending, undo) at the foot of the screen.
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                // MARK: First sync: where the toast sits, while none is up.
                if let toast = app.toast {
                    ToastView(toast: toast) { action in
                        Task { await app.run(action) }
                    }
                    .frame(maxWidth: 480)
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    FirstSyncNotice(key: firstSyncKey)
                        .frame(maxWidth: 480)
                }
            }
            .padding(.bottom, 12)
        }
        .animation(.smooth(duration: 0.25), value: app.toast)
        // MARK: Keyboard
        // ↓ ↑, ⌦ ⌘⌫ and Esc beside the menu's keys, outside the columns' stacks.
        .background { MailKeyAlternates() }
        .task { await demoLaunch() }
        // The iPad's Inbox is the account's; All inboxes is its own in the sidebar.
        .onAppear { app.inboxMergesAccounts = false }
    }

    // MARK: Columns

    /// The sidebar (landscape), the list and the thread, side by side. The sidebar floats on
    /// its own glass beside the list, as it does over Inbox zero's sky; each column has its
    /// own stack and bar, so no split view lays them out (its hidden sidebar column kept an
    /// empty strip beside the glass).
    private var columns: some View {
        HStack(spacing: 0) {
            if isLandscape && showsSidebar && !isThreadFullScreen {
                sidebarPanel
            }
            if !isThreadFullScreen {
                listColumn
                    .frame(width: Self.listWidth)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Rectangle()
                    .fill(Color.borderSubtle)
                    .frame(width: 1)
                    .ignoresSafeArea()
            }
            ThreadColumn(
                list: list, selection: $selection, isFullScreen: isThreadFullScreen,
                hideColumns: isLandscape ? { setFullScreen(true) } : nil
            ) {
                setFullScreen(false)
            }
        }
        .background(Color.bgList.ignoresSafeArea())
    }

    /// Inbox zero: the sky over the whole screen, the sidebar's glass floating over it
    /// (landscape), and the list's bar across the rest, with no thread.
    private var inboxZero: some View {
        HStack(spacing: 0) {
            if isLandscape && showsSidebar {
                sidebarPanel
            }
            listColumn
        }
        .background { InboxZeroView(leadingInset: isLandscape && showsSidebar ? Self.sidebarWidth + 16 : 0) }
    }

    /// The landscape sidebar beside the list, with mail and at Inbox zero alike: its glass
    /// 8 pt from the screen's sides and bottom, and its top over the safe area's by as much
    /// as puts its header's button level with the columns' bars (measured: the bars' items
    /// sit lower than the safe area's top suggests).
    private var sidebarPanel: some View {
        // Nothing after it: the list's own 8 pt inset is the gap, as on the list's other
        // side.
        floatingPanel
            .padding([.leading, .bottom], 8)
            .ignoresSafeArea(edges: .bottom)
            .padding(.top, -12)
            .transition(.move(edge: .leading).combined(with: .opacity))
    }

    /// The listing the first-sync card speaks for: the account's inbox, or the list shown
    /// (All inboxes, every account's).
    private var firstSyncKey: ListingKey? {
        switch list {
        case .inbox: app.inboxKey
        case .listing(let key): key
        }
    }

    private var listColumn: some View {
        ListColumn(
            list: list, selection: $selection, isSidebarHidden: !(isLandscape && showsSidebar),
            sidebarButton: sidebarButton
        )
    }

    /// The list bar's sidebar button, while the sidebar is hidden: shows it (floating over
    /// the columns in portrait, 06 · Sidebar shown · Portrait). The thread's own button
    /// hides the sidebar and the list together.
    private var sidebarButton: ListColumn.SidebarButton {
        ListColumn.SidebarButton(label: "Show sidebar") { setSidebar(shown: true) }
    }

    // MARK: Portrait's floating sidebar

    @ViewBuilder
    private var floatingSidebar: some View {
        if floatsSidebar {
            ZStack(alignment: .topLeading) {
                Color.scrim
                    .ignoresSafeArea()
                    .onTapGesture { setSidebar(shown: false) }
                    .accessibilityLabel(Text("Hide sidebar"))
                    .accessibilityAddTraits(.isButton)
                floatingPanel
                    .padding(8)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
    }

    /// The sidebar on its own glass, as the system floats it.
    private var floatingPanel: some View {
        SidebarView(list: $list) { setSidebar(shown: false) }
            .frame(width: Self.sidebarWidth)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    // MARK: Changes

    /// Space between the status bar and the top row (the bars, the sidebar's glass).
    private static let topGap: CGFloat = 8
    /// The list column's width (Figma: 384).
    private static let listWidth: CGFloat = 384
    /// The sidebar's width (Figma: 320, floating 8 pt in).
    private static let sidebarWidth: CGFloat = 320

    private func setSidebar(shown: Bool) {
        withAnimation(.smooth) {
            if isLandscape {
                showsSidebar = shown
            } else {
                floatsSidebar = shown
            }
        }
    }

    private func setFullScreen(_ fullScreen: Bool) {
        withAnimation(.smooth) {
            isThreadFullScreen = fullScreen
            floatsSidebar = false
            // Back from the thread on its own: every column again.
            if !fullScreen, isLandscape { showsSidebar = true }
        }
    }

    /// Debug builds show a screen of the iPad's at launch, for screenshots: `-Split social`
    /// (a split inbox category: the sample's Social is Inbox zero), `-Sidebar shown` (06 ·
    /// Sidebar shown · Portrait) or `-Sidebar hidden` (06 · Sidebar hidden).
    private func demoLaunch() async {
        #if DEBUG
        if let name = DemoLaunch.string("Split"), let category = SplitCategory.allCases.first(where: { "\($0)" == name }) {
            try? await Task.sleep(for: .seconds(2))
            await app.selectSplit(category)
        }
        switch DemoLaunch.string("Sidebar") {
        case "shown":
            try? await Task.sleep(for: .seconds(1))
            setSidebar(shown: true)
        case "hidden":
            try? await Task.sleep(for: .seconds(1))
            setSidebar(shown: false)
        default:
            break
        }
        #endif
    }

    /// Debug builds open the thread on its own at launch, for screenshots:
    /// `-ThreadFullScreen YES`.
    private static var fullScreenAtLaunch: Bool {
        DemoLaunch.bool("ThreadFullScreen")
    }
}
