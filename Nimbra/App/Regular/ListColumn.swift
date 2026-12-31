import NimbraCore
import SwiftUI

/// The list column of the iPad's split view (02 · Inbox): its bar (Show sidebar while the
/// sidebar is hidden, the title with today's date or the account under it, More and
/// Compose), then the inbox or the mailbox picked in the sidebar. A row picks the thread the
/// column beside it shows.
struct ListColumn: View {
    let list: ListChoice
    @Binding var selection: MailThread.ID?
    @Binding var pulled: CGFloat
    /// The sidebar is hidden: the bar has the sidebar button, and the inbox has its chips.
    let isSidebarHidden: Bool
    /// What the sidebar button says and does: shows the sidebar.
    let sidebarButton: SidebarButton
    /// Gatekeeper is open over the list.
    @Binding var showsGatekeeper: Bool
    /// The sender group open over the list.
    @Binding var senderGroup: SenderGroupRef?
    @Environment(AppModel.self) private var app
    @Environment(\.showsDuoInboxListActions) private var showsDuoInboxListActions

    var body: some View {
        NavigationStack(path: path) {
            Group {
                switch list {
                case .inbox where app.isInEmptySpace:
                    // With no account in the Space, the sidebar offers to add one.
                    Color.clear
                case .inbox:
                    InboxList(showsChips: isSidebarHidden && !app.isInboxZero(list), showsInboxZero: !app.isInboxZero(list), pulled: $pulled)
                case .listing(let key):
                    MailboxListView(key: key, showsInboxZero: !app.isInboxZero(list), inboxZeroPull: $pulled)
                        .environment(\.listInset, 8)
                case .scheduled(let scheduled):
                    ScheduledView(list: scheduled)
                        .environment(\.listInset, 8)
                case .templates, .calendar:
                    TemplatesView()
                }
            }
            .containerBackground(.clear, for: .navigation)
            .navigationDestination(isPresented: $showsGatekeeper) {
                GatekeeperView(key: key)
                    .environment(\.selectedThread, .some(selection))
                    .environment(\.selectThread) { selection = $0 }
                    .environment(\.gatekeeper, gatekeeper)
            }
            .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                if case .senderGroup(let ref) = page { SenderGroupView(ref: ref) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaBar(edge: .top) { bar }
        }
        .environment(\.pushesMailboxPages, true)
        .environment(\.gatekeeper, gatekeeper)
        // Rows, an open group's too, pick the thread beside the list; none is pushed over it.
        .environment(\.selectedThread, .some(selection))
        .environment(\.selectThread) { selection = $0 }
    }

    /// The open group as the stack's page.
    private var path: Binding<[MailboxNavigation.MailboxPage]> {
        Binding {
            senderGroup.map { [.senderGroup($0)] } ?? []
        } set: { pages in
            senderGroup = pages.lazy.compactMap { page in
                if case .senderGroup(let ref) = page { ref } else { nil }
            }.first
        }
    }

    /// The bar's sidebar button.
    struct SidebarButton {
        let label: LocalizedStringKey
        let leadingInset: CGFloat
        let action: () -> Void
    }

    /// Its threads show beside the list: nothing to pop when one is answered.
    private var gatekeeper: GatekeeperPlace {
        GatekeeperPlace(key: key, open: { showsGatekeeper = true }, leaveThread: { selection = nil }, close: { showsGatekeeper = false })
    }

    // MARK: Bar

    /// The list's key, where it is selected in.
    private var key: ListingKey? { app.listingKey(list) }

    /// The Scheduled list and the templates have nothing to select or mark as read.
    private var hasMore: Bool {
        switch list {
        case .inbox, .listing: true
        case .scheduled, .templates, .calendar: false
        }
    }

    /// Nothing listed and nothing unread: More has nothing to offer (the inbox's has its filter).
    private var isMoreEmpty: Bool {
        guard list != .inbox, let key else { return false }
        return app.selectableThreads(in: key).isEmpty && (!app.hasUnread(in: key) || app.listsAccountsToSignIn(list))
    }

    @ViewBuilder
    private var bar: some View {
        if app.isSelecting(in: key) {
            // MARK: Selection: how many are picked, Select all and Cancel.
            HStack(spacing: 8) {
                SelectionTitle()
                    .frame(maxWidth: .infinity, alignment: .leading)
                SelectAllButton()
                CancelSelectionButton()
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(height: 44)
            .padding(.bottom, 8)
        } else {
            listBar
        }
    }

    private var listBar: some View {
        HStack(spacing: 8) {
            if isSidebarHidden {
                GlassIconButton(icon: .sidebar, label: sidebarButton.label, action: sidebarButton.action)
                    .padding(.trailing, 4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .nimbraText(.subject)
                    .foregroundStyle(Color.textPrimary)
                subtitle
                    .textCase(.uppercase)
                    .nimbraText(.overline)
                    .foregroundStyle(subtitleColor)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if showsDuoInboxListActions && (list == .inbox || list == .listing(.allInboxes)) {
                GlassIconButton(icon: .search, label: "Search") { app.isSearching = true }
            }
            if hasMore {
                Menu {
                    more
                } label: {
                    Icon(.more)
                        .foregroundStyle(Color.textPrimary)
                        .frame(width: GlassIconButton.size, height: GlassIconButton.size)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("More"))
                .disabled(isMoreEmpty)
            }
            ComposeButton { Task { await app.compose() } }
        }
        .padding(.leading, isSidebarHidden ? sidebarButton.leadingInset : 20)
        .padding(.trailing, 12)
        // Level with the thread's bar beside it: the buttons' centres 22 pt under the safe
        // area's top, as the system bar's items.
        .frame(height: 44)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var more: some View {
        @Bindable var app = app
        // Not while accounts to sign in to are listed in the mail's place: it isn't in sight.
        if let key, !app.listsAccountsToSignIn(list), !app.selectableThreads(in: key).isEmpty {
            Button("Select") { withAnimation(.smooth(duration: 0.25)) { app.beginSelecting(in: key) } }
        }
        if list == .inbox {
            // All or only the unread, as the list's filter was.
            Picker(selection: $app.inboxFilter) {
                ForEach(InboxFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            } label: {
                Text("Show")
            }
            .pickerStyle(.inline)
        }
        if let key, !app.listsAccountsToSignIn(list) { MarkAllReadButton(key: key) }
    }

    // MARK: Title

    /// The inbox, or the mailbox's name (a label's own, All inboxes).
    private var title: String {
        switch list {
        case .inbox:
            return String(localized: "Inbox")
        case .listing(let key):
            if key == .allInboxes { return String(localized: "All inboxes") }
            if let title = key.mailbox.title { return String(localized: title) }
            if case .label(let id) = key.mailbox { return app.labels(key.account).first { $0.id == id }?.name ?? app.sharedFolder(id, in: key.account)?.title ?? "" }
            return ""
        case .scheduled:
            return String(localized: "Scheduled")
        case .templates, .calendar:
            return String(localized: "Templates")
        }
    }

    /// Under the title: the date (offline, what waits), as All inboxes has it too; every
    /// account (another mailbox of them all), what a reminder is, else the account.
    private var subtitle: Text {
        switch list {
        case .inbox:
            if let subtitle = app.connectionSubtitle { return Text(verbatim: subtitle) }
            return Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
        case .listing(let key):
            if key == .allInboxes { return Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day()) }
            if key.isEveryAccount { return Text("All accounts") }
            if key.mailbox == .reminders { return Text("If nobody replies") }
            if case .label(let id) = key.mailbox, let shared = app.sharedFolder(id, in: key.account) { return Text(verbatim: shared.mailbox) }
            return Text(verbatim: app.account(key.account)?.name ?? "")
        case .scheduled(let scheduled):
            guard let account = scheduled.account else { return Text("All accounts") }
            return Text(verbatim: app.account(account)?.name ?? "")
        case .templates, .calendar:
            return Text("All accounts")
        }
    }

    private var subtitleColor: Color {
        list == .inbox && app.connectionSubtitle != nil ? .accentAmber : .textFaint
    }
}
