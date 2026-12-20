import SwiftUI

/// The iPad's layout (the regular width, `AppLayout.regular`): the floating sidebar, the
/// list and the thread (02 · Inbox), each column with its own bar.
///
/// - Landscape opens with the sidebar where the thread keeps room beside it
///   (`RegularColumnWidths`); hiding it leaves the list and a wider thread (06 · Sidebar
///   hidden).
/// - Portrait, and a landscape window too narrow for it (the iPhone Duo's open screens), opens
///   without it; Show sidebar floats it over the list and the thread, over a scrim (06 ·
///   Sidebar shown · Portrait).
/// - In landscape, the thread's sidebar button (before Done) hides the sidebar and the list, and the
///   thread fills the screen on its own (03 · Thread), with Back to Inbox; so does a
///   notification.
/// - Inbox zero (07) has no thread column: the list's bar spans the screen and the sky
///   spreads behind the sidebar.
struct RegularSplitView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The sidebar beside the list, where it docks.
    @State private var showsSidebar = true
    /// The sidebar floating over the list, where it doesn't.
    @State private var floatsSidebar = false
    @Binding var list: ListChoice
    @State private var selection: MailThread.ID?
    @State private var isThreadFullScreen = RegularSplitView.fullScreenAtLaunch
    /// The width the columns share, once measured.
    @State private var widths: RegularColumnWidths?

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
        .onGeometryChange(for: RegularColumnWidths.self) { proxy in
            let insets = proxy.safeAreaInsets
            return RegularColumnWidths(
                available: proxy.size.width,
                isLandscape: proxy.size.width + insets.leading + insets.trailing > proxy.size.height + insets.top + insets.bottom
            )
        } action: { measured in
            // Opens with the sidebar where it docks, without it elsewhere; turning the iPad
            // across that line starts over.
            if measured.canDockSidebar != widths?.canDockSidebar {
                showsSidebar = measured.canDockSidebar
                floatsSidebar = false
            }
            widths = measured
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

    /// The sidebar (where it docks), the list and the thread, side by side. The sidebar floats on
    /// its own glass beside the list, as it does over Inbox zero's sky; each column has its
    /// own stack and bar, so no split view lays them out (its hidden sidebar column kept an
    /// empty strip beside the glass).
    private var columns: some View {
        HStack(spacing: 0) {
            // The sidebar, the list and their separator leave and come back as one, so the
            // thread's edge stays against the separator the whole way (a crossfade with
            // Reduce Motion).
            if !isThreadFullScreen {
                HStack(spacing: 0) {
                    if isSidebarDocked {
                        sidebarPanel
                    }
                    listColumn
                        .frame(width: widths?.list ?? RegularColumnWidths.listWidth)
                    Rectangle()
                        .fill(Color.borderSubtle)
                        .frame(width: RegularColumnWidths.separatorWidth)
                        .ignoresSafeArea()
                }
                .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
            ThreadColumn(
                list: list, selection: $selection, isFullScreen: isThreadFullScreen,
                hidesSidebar: isSidebarDocked,
                hideColumns: isLandscape ? { setFullScreen(true) } : nil
            ) {
                setFullScreen(false)
            }
        }
        .background(Color.bgList.ignoresSafeArea())
    }

    /// Inbox zero: the sky over the whole screen, the sidebar's glass floating over it
    /// (where it docks), and the list's bar across the rest, with no thread.
    private var inboxZero: some View {
        HStack(spacing: 0) {
            if isSidebarDocked {
                sidebarPanel
            }
            listColumn
        }
        .background { InboxZeroView(leadingInset: isSidebarDocked ? RegularColumnWidths.sidebarWidth + 16 : 0) }
    }

    /// The landscape sidebar beside the list, with mail and at Inbox zero alike: its glass
    /// 8 pt from the screen's sides and bottom, and its top over the safe area's by as much
    /// as puts its header's button level with the columns' bars (measured: the bars' items
    /// sit lower than the safe area's top suggests).
    private var sidebarPanel: some View {
        // Nothing after it: the list's own 8 pt inset is the gap, as on the list's other
        // side.
        floatingPanel
            .padding(.leading, RegularColumnWidths.sidebarInset)
            .padding(.bottom, 8)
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
            list: list, selection: $selection, isSidebarHidden: !isSidebarDocked,
            sidebarButton: sidebarButton
        )
    }

    /// The list bar's sidebar button, while the sidebar is hidden: shows it (floating over
    /// the columns where it doesn't dock, 06 · Sidebar shown · Portrait). The thread's own button
    /// hides the sidebar and the list together.
    private var sidebarButton: ListColumn.SidebarButton {
        // When the sidebar floats in a narrow landscape window, keep the leading button
        // a chrome margin from the display edge, matching its top clearance on iPhone Duo.
        let inset = widths?.isLandscape == true && !canDockSidebar ? FloatingChrome.margin : 12
        return ListColumn.SidebarButton(label: "Show sidebar", leadingInset: inset) { setSidebar(shown: true) }
    }

    // MARK: The floating sidebar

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
            .frame(width: RegularColumnWidths.sidebarWidth)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    // MARK: Changes

    /// Space between the status bar and the top row (the bars, the sidebar's glass).
    private static let topGap: CGFloat = 8

    /// Landscape until measured, as the iPad opens.
    private var isLandscape: Bool { widths?.isLandscape ?? true }
    /// Whether the sidebar can sit beside the list (`RegularColumnWidths.canDockSidebar`).
    private var canDockSidebar: Bool { widths?.canDockSidebar ?? false }
    /// The sidebar beside the list, not floating.
    private var isSidebarDocked: Bool { canDockSidebar && showsSidebar }

    private func setSidebar(shown: Bool) {
        withAnimation(.smooth) {
            if canDockSidebar {
                showsSidebar = shown
            } else {
                floatsSidebar = shown
            }
        }
    }

    private func setFullScreen(_ fullScreen: Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth) {
            isThreadFullScreen = fullScreen
            floatsSidebar = false
            // Back from the thread on its own: every column again.
            if !fullScreen, canDockSidebar { showsSidebar = true }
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
