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
    @Environment(\.usesDuoSideReaderToolbar) private var usesDuoSideReaderToolbar
    /// The sidebar beside the list, where it docks.
    @State private var showsSidebar = true
    /// The sidebar floating over the list, where it doesn't.
    @State private var floatsSidebar = false
    @Binding var navigation: MailboxNavigation
    /// The first thread shown automatically beside a list, before the user opens one.
    @State private var previewThread: MailThread.ID?
    @State private var pulled: CGFloat = 0
    @State private var wantsThreadFullScreen = RegularSplitView.fullScreenAtLaunch
    /// The width the columns share, once measured.
    @State private var widths: RegularColumnWidths?
    @State private var toastTop: CGFloat?

    private var list: ListChoice { navigation.list }

    private var selection: Binding<MailThread.ID?> {
        Binding {
            navigation.readerThread ?? previewThread
        } set: { thread in
            navigation.readerThread = thread
            previewThread = nil
        }
    }

    /// The list's first thread. None over Gatekeeper: a mail nobody tapped would open, and be
    /// marked read, as each sender is answered. Nor one in a group, whose row is not listed.
    private var firstPreview: MailThread.ID? {
        guard !navigation.showsGatekeeper else { return nil }
        let threads = app.threads(in: list)
        guard let key = app.listingKey(list) else { return threads.first?.id }
        return app.entries(in: key, threads: threads).lazy.compactMap { entry in
            if case .thread(let thread) = entry { thread.id } else { nil }
        }.first
    }

    /// Fullscreen only while there is a thread to show. The list is available even
    /// on the update that clears the selection, before the change handler runs.
    private var isThreadFullScreen: Bool { wantsThreadFullScreen && selection.wrappedValue != nil }

    var body: some View {
        columns
        // The bars and the sidebar's glass a little lower than the status bar's text.
        .safeAreaPadding(.top, Self.topGap)
        .overlay { floatingSidebar }
        .onGeometryChange(for: RegularColumnWidths.self) { proxy in
            let insets = proxy.safeAreaInsets
            return RegularColumnWidths(
                available: proxy.size.width,
                isLandscape: proxy.size.width + insets.leading + insets.trailing > proxy.size.height + insets.top + insets.bottom,
                leadingInset: insets.leading, trailingInset: insets.trailing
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
        .onChange(of: app.threads(in: list).map(\.id), initial: true) { previous, ids in
            // A reader carried from another layout can arrive before its list has loaded.
            // A thread that leaves a loaded list, on the other hand, gives way to the next.
            if let thread = navigation.readerThread, !app.isShown(thread, in: list), !app.isLoading(list),
               previous.contains(thread) || app.thread(thread) == nil {
                navigation.readerThread = nil
            }
            if previewThread.map({ !ids.contains($0) }) ?? true { previewThread = firstPreview }
        }
        // The Inbox lists another inbox, or every account's lists are another Space's: a group
        // left open in the one before goes.
        .onChange(of: app.inboxKey) { _, key in navigation.leaveInboxGroup(for: key) }
        .onChange(of: app.activeSpace) {
            if navigation.listGroup?.key.isEveryAccount == true { navigation.listGroup = nil }
        }
        // Back to the inbox from Gatekeeper, with no thread left open.
        .onChange(of: navigation.showsGatekeeper) { _, shows in
            if !shows, selection.wrappedValue == nil { previewThread = firstPreview }
        }
        .onChange(of: selection.wrappedValue) { _, selected in
            if selected == nil, wantsThreadFullScreen { setFullScreen(false) }
        }
        .onChange(of: list) { _, _ in
            app.inboxMergesAccounts = false
            previewThread = firstPreview
            withAnimation(.smooth) { floatsSidebar = false }
        }
        .onChange(of: app.accountID) {
            if list == .inbox { navigation.inboxThread = nil }
            app.inboxMergesAccounts = false
        }
        // A tapped notification's thread fills the screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            navigation.readerThread = notified.id
            setFullScreen(true)
            app.notifiedThread = nil
        }
        // MARK: Sending
        // Notices (sending, undo) at the foot of the screen.
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                // MARK: First sync: where the toast sits, while none is up.
                if let toast = app.windowToast {
                    ToastView(toast: toast, maxWidth: 480) { action in
                        Task { await app.run(action) }
                    }
                    .environment(\.toastAlignment, widths?.toastAlignment(
                        sidebarDocked: isSidebarDocked, inboxZero: app.isInboxZero(list) && !isThreadFullScreen,
                        fullScreen: isThreadFullScreen
                    ) ?? ToastAlignment())
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    FirstSyncNotice(key: firstSyncKey)
                        .frame(maxWidth: 480)
                }
            }
            // A Duo reader also has its actions at the bottom of this window.
            .padding(.bottom, 12 + (hasReaderFooter ? ThreadColumn.footerHeight : 0))
        }
        .environment(\.inboxZeroToastTop, app.windowToast == nil ? nil : toastTop)
        .animation(.smooth(duration: 0.25), value: app.windowToast)
        // MARK: Keyboard
        // ↓ ↑, ⌦ ⌘⌫ and Esc beside the menu's keys, outside the columns' stacks.
        .background { MailKeyAlternates() }
        .task { await demoLaunch() }
        // The iPad's Inbox is the account's. If the merged Inbox on the cover opened a
        // thread from another account, keep that list available to the reader on arrival.
        .onAppear {
            if list != .inbox || navigation.readerThread?.account == nil || navigation.readerThread?.account == app.accountID {
                app.inboxMergesAccounts = false
            }
        }
    }

    // MARK: Columns

    private var hasReaderFooter: Bool {
        usesDuoSideReaderToolbar && selection.wrappedValue != nil && (!app.isInboxZero(list) || isThreadFullScreen)
    }

    /// The list stays in place at Inbox zero so its pull to refresh continues when mail arrives.
    /// At Inbox zero the list fills the space beside the sidebar, with the sky behind both.
    private var columns: some View {
        let inboxZero = app.isInboxZero(list) && !isThreadFullScreen
        return HStack(spacing: 0) {
            // The sidebar, the list and their separator leave and come back as one, so the
            // thread's edge stays against the separator the whole way (a crossfade with
            // Reduce Motion).
            if !isThreadFullScreen {
                HStack(spacing: 0) {
                    if isSidebarDocked {
                        sidebarPanel
                    }
                    listColumn
                        .frame(width: inboxZero ? nil : widths?.list ?? RegularColumnWidths.listWidth)
                    if !inboxZero {
                        Rectangle()
                            .fill(Color.borderSubtle)
                            .frame(width: RegularColumnWidths.separatorWidth)
                            .ignoresSafeArea()
                    }
                }
                .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
            if !inboxZero {
                ThreadColumn(
                    list: list, selection: selection, isFullScreen: isThreadFullScreen,
                    hidesSidebar: isSidebarDocked,
                    hideColumns: isLandscape ? { setFullScreen(true) } : nil
                ) {
                    setFullScreen(false)
                }
                .environment(\.asksAboutSender, navigation.showsGatekeeper)
                .environment(\.gatekeeper, GatekeeperPlace(
                    key: gatekeeperKey, open: {}, leaveThread: { selection.wrappedValue = nil }, close: { navigation.showsGatekeeper = false }
                ))
            }
        }
        .background {
            if inboxZero {
                InboxZeroView(leadingInset: isSidebarDocked ? RegularColumnWidths.sidebarWidth + 16 : 0, pull: pulled)
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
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
        case .scheduled, .templates: nil
        }
    }

    /// The inbox Gatekeeper is open over.
    private var gatekeeperKey: ListingKey? {
        if case .listing(let key) = list { key } else { app.inboxKey }
    }

    private var listColumn: some View {
        ListColumn(
            list: list, selection: selection, pulled: $pulled, isSidebarHidden: !isSidebarDocked,
            sidebarButton: sidebarButton, showsGatekeeper: $navigation.showsGatekeeper, senderGroup: $navigation.listGroup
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
            FloatingSidebar(list: $navigation.list) { setSidebar(shown: false) }
        }
    }

    /// The sidebar on its own glass, as the system floats it.
    private var floatingPanel: some View {
        SidebarView(list: $navigation.list) { setSidebar(shown: false) }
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
            if fullScreen { navigation.readerThread = selection.wrappedValue }
            wantsThreadFullScreen = fullScreen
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
