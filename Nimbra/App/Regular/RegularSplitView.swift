import SwiftUI

/// The iPad's layout (the regular width, `AppLayout.regular`): the floating sidebar, the
/// list and the thread (02 · Inbox), each column with its own bar.
///
/// - Landscape opens with the sidebar; hiding it leaves the list and a wider thread
///   (06 · Sidebar hidden).
/// - Portrait opens without it; Show sidebar floats it over the list and the thread, over a
///   scrim (06 · Sidebar shown · Portrait).
/// - A thread opened twice from the list, or from a notification, fills the screen on its
///   own (03 · Thread), with Back to Inbox.
/// - Inbox zero (07) has no thread column: the list's bar spans the screen and the sky
///   spreads behind the sidebar.
struct RegularSplitView: View {
    @Environment(AppModel.self) private var app
    /// The sidebar beside the list, in landscape.
    @State private var showsSidebar = true
    /// The sidebar floating over the list, in portrait.
    @State private var floatsSidebar = false
    @State private var list = ListChoice.inbox
    @State private var selection: MailThread.ID?
    @State private var isThreadFullScreen = RegularSplitView.fullScreenAtLaunch
    @State private var isLandscape = true

    var body: some View {
        Group {
            if app.isInboxZero(list), !isThreadFullScreen {
                inboxZero
            } else {
                columns
            }
        }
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
            if let toast = app.toast {
                ToastView(toast: toast) { action in
                    Task { await app.run(action) }
                }
                .frame(maxWidth: 480)
                .padding(.bottom, 12)
                .id(toast.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: app.toast)
        .task { await demoLaunch() }
    }

    // MARK: Columns

    /// The sidebar (landscape), the list and the thread.
    private var columns: some View {
        NavigationSplitView(columnVisibility: visibility) {
            sidebar
        } content: {
            listColumn
                .navigationSplitViewColumnWidth(min: Self.listWidth, ideal: Self.listWidth, max: Self.listWidth)
        } detail: {
            ThreadColumn(list: list, selection: $selection, isFullScreen: isThreadFullScreen) {
                setFullScreen(false)
            }
            .toolbar(removing: .sidebarToggle)
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// Inbox zero: the sky over the whole screen, the sidebar's glass floating over it
    /// (landscape), and the list's bar across the rest, with no thread.
    private var inboxZero: some View {
        HStack(spacing: 0) {
            if isLandscape && showsSidebar {
                // 32 pt from the top, as beside the columns, and 8 from the other edges.
                floatingPanel
                    .padding([.leading, .bottom, .trailing], 8)
                    .padding(.top, 32)
                    .ignoresSafeArea(edges: .vertical)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            listColumn
        }
        .background { InboxZeroView(leadingInset: isLandscape && showsSidebar ? Self.sidebarWidth + 16 : 0) }
    }

    private var sidebar: some View {
        SidebarView(list: $list) { setSidebar(shown: false) }
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(Self.sidebarWidth)
    }

    private var listColumn: some View {
        ListColumn(
            list: list, selection: $selection, isSidebarHidden: !(isLandscape && showsSidebar),
            sidebarButton: sidebarButton
        )
        .toolbar(removing: .sidebarToggle)
        // A shortcut: a row tapped twice fills the screen with its thread.
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if selection != nil { setFullScreen(true) }
        })
    }

    /// The columns shown: the sidebar only in landscape, the thread alone when it fills the
    /// screen. A swipe that hides or shows the sidebar is kept.
    private var visibility: Binding<NavigationSplitViewVisibility> {
        Binding {
            if isThreadFullScreen { return .detailOnly }
            return isLandscape && showsSidebar ? .all : .doubleColumn
        } set: { visibility in
            guard !isThreadFullScreen, isLandscape else { return }
            showsSidebar = visibility == .all
        }
    }

    /// The list bar's sidebar button. In landscape the sidebar button steps back a column
    /// at a time: the sidebar's own hides the sidebar, then the list's hides the list, and
    /// the thread's Back to Inbox brings both back. In portrait it floats the sidebar over
    /// the columns (06 · Sidebar shown · Portrait).
    private var sidebarButton: ListColumn.SidebarButton {
        if isLandscape, selection != nil {
            ListColumn.SidebarButton(label: "Hide list") { setFullScreen(true) }
        } else {
            ListColumn.SidebarButton(label: "Show sidebar") { setSidebar(shown: true) }
        }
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
