import NimbraCore
import SwiftUI

/// 11 · a mailbox's list: All inboxes or another mailbox of every account (each row tagged
/// with its account), a Split Inbox
/// category, Starred, Snoozed and Reminders (by when they come back), Drafts and Sent
/// (who they are to), Done, All Mail, Spam, Trash or a label. What the device keeps at
/// once, then up to date; more as it scrolls; pull to refresh.
struct MailboxListView: View {
    let key: ListingKey
    let usesMailboxPath: Bool
    /// On the upright Duo the mailbox is the tab's root, with the reader pushed over it.
    var portraitPath: Binding<[MailboxNavigation.MailboxPage]>?
    var onPortraitAccountSelected: () -> Void
    /// The regular split view draws its own shared Inbox zero sky.
    var showsInboxZero: Bool
    var inboxZeroPull: Binding<CGFloat>?
    @Environment(AppModel.self) private var app
    @State private var portraitHeader: InboxHeader
    @Environment(\.barNamesFolder) private var barNamesFolder
    @State private var labelEdit: LabelEdit?
    @State private var labelling: LabelRequest?
    @State private var deleting: MailThread.ID?
    /// Whose sender "Always show in…" is about.
    @State private var sorting: MailThread.ID?
    /// Trash or Spam asked to be emptied (`EmptyBinButton`). Debug builds ask at launch,
    /// for screenshots: `-EmptyBin YES` (with `-Mailbox trash`).
    @State private var emptying: ListingKey?
    /// The row whose swipe buttons show, and the thread a swipe is snoozing.
    @State private var openRow: String?
    @State private var snoozing: MailThread.ID?
    @Environment(\.listInset) private var listInset
    /// Beside a thread (iPad, Duo): no tabs under the list, so the selection's bar sits at
    /// its foot.
    @Environment(\.selectThread) private var selectThread
    @Environment(\.pushesMailboxPages) private var pushesMailboxPages
    /// How far the list is pulled down: Inbox zero's words come down with it.
    @State private var pulled: CGFloat = 0

    init(
        key: ListingKey, usesMailboxPath: Bool = false, portraitPath: Binding<[MailboxNavigation.MailboxPage]>? = nil,
        reservesHeaderSpace: Bool = true, onPortraitAccountSelected: @escaping () -> Void = {},
        showsInboxZero: Bool = true, inboxZeroPull: Binding<CGFloat>? = nil
    ) {
        self.key = key
        self.usesMailboxPath = usesMailboxPath
        self.portraitPath = portraitPath
        self.onPortraitAccountSelected = onPortraitAccountSelected
        self.showsInboxZero = showsInboxZero
        self.inboxZeroPull = inboxZeroPull
        _portraitHeader = State(initialValue: InboxHeader(reservesSpace: reservesHeaderSpace))
    }

    var body: some View {
        if let portraitPath {
            NavigationStack(path: portraitPath) {
                list
                    .inboxHeader(.list)
                    .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                        switch page {
                        case .thread(let id):
                            let asks = portraitPath.wrappedValue.contains(.gatekeeper)
                            ThreadReader(id: id, source: asks ? nil : .list(.listing(key))).environment(\.asksAboutSender, asks)
                        case .gatekeeper: GatekeeperView(key: key).inboxHeader(.gatekeeper)
                        case .senderGroup(let ref): SenderGroupView(ref: ref)
                        case .mailbox, .scheduled, .templates: EmptyView()
                        }
                    }
            }
            .environment(\.pushesMailboxPages, true)
            .environment(\.gatekeeper, GatekeeperPlace(key: key, pages: portraitPath))
            .environment(portraitHeader)
            .overlay(alignment: .top) {
                Group {
                    if app.isSelecting(in: key), portraitPath.wrappedValue.isEmpty || app.selection?.sender != nil {
                        SelectionHeaderRow()
                            .transition(.opacity)
                    } else {
                        InboxHeaderRow(header: portraitHeader) {
                            if !portraitPath.wrappedValue.isEmpty { portraitPath.wrappedValue.removeLast() }
                        } listLeading: {
                            InboxToolbar.Account(didSelect: onPortraitAccountSelected)
                        } listTitle: {
                            if barNamesFolder {
                                InboxToolbar.Title()
                            } else {
                                NavTitle(title: Text(title), subtitle: subtitle, wrapsAtAccessibilitySizes: true)
                            }
                        } listFirst: {
                            InboxToolbar.Search()
                        } listSecond: {
                            Menu {
                                moreItems(app.listings[key]?.threads ?? [])
                            } label: {
                                ChromeIcon(icon: .more)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("More"))
                            .disabled(isMoreEmpty)
                        }
                    }
                }
                .accessibilitySortPriority(1)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    if portraitHeader.reservesSpace { portraitHeader.reservedHeight = $0 }
                }
            }
            .animation(.smooth(duration: 0.25), value: app.isSelecting(in: key))
        } else {
            list
        }
    }

    @ViewBuilder
    private var list: some View {
        let listing = app.listings[key]
        let threads = app.shownThreads(in: key)
        let toSignIn = app.accountsToSignIn(for: key)
        ScrollView {
            if key.mailbox == .inbox, toSignIn.isEmpty {
                SignedOutCard(key: key)
                    .padding(.top, 8)
            }
            GatekeeperLine(key: key, overZero: threads.isEmpty && listing?.isListed == true)
                .padding(.top, 8)
            // Opened by Show all under the Unread filter: only the unread, until asked.
            if app.filter(for: key) == .unread, key != app.inboxKey {
                Button { withAnimation(.smooth(duration: 0.25)) { app.unreadStarred = nil } } label: {
                    Text("Show all")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.accent)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if !threads.isEmpty {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if AppModel.bin(of: key.mailbox) != nil {
                        EmptyBinButton(key: key, emptying: $emptying)
                            .padding(.horizontal, max(0, 16 - listInset))
                            .padding(.top, 8)
                            .padding(.bottom, 4)
                    }
                    let entries = app.entries(in: key, threads: threads)
                    let grouped = Dictionary(entries.compactMap { entry in
                        if case .group = entry { (entry.id, entry) } else { nil }
                    }, uniquingKeysWith: { first, _ in first })
                    ForEach(Self.groups(entries.map(\.thread), in: key, app: app)) { group in
                        Text(verbatim: group.title)
                            .nimbraText(.overline)
                            .foregroundStyle(Color.textFaint)
                            // Level with the bar's title, the rows' inset taken off.
                            .padding(.horizontal, 20 - listInset)
                            .padding(.top, 8)
                            .padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.threads) { thread in
                            if case .group(let sender, let members) = grouped[thread.id] {
                                SenderGroupLink(key: key, sender: sender, threads: members, pushesPage: usesMailboxPath || pushesMailboxPages)
                                    .environment(\.listsEveryAccount, key.isEveryAccount)
                            } else {
                                MailboxThreadLink(thread: thread, mailbox: key.mailbox, labelling: $labelling, deleting: $deleting, sorting: $sorting, openRow: $openRow, snoozing: $snoozing, listKey: key, usesMailboxPath: usesMailboxPath)
                            }
                        }
                    }
                    if listing?.nextPage != nil {
                        ListEnd(key: key, rows: entries.count) { await app.loadMoreListing(key) }
                            .padding(.vertical, 16)
                    }
                }
                .padding(.horizontal, listInset)
                .padding(.bottom, 24)
            } else if listing?.isListed == true {
                // An inbox's Inbox zero fills the screen behind the bar (below).
                if key.mailbox == .inbox {
                    // Give the empty scroll view its full width so it can be pulled.
                    Color.clear.frame(height: 0)
                        .frame(maxWidth: .infinity)
                } else {
                    EmptyMailboxView(mailbox: key.mailbox, name: title)
                        .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
                }
            } else if !toSignIn.isEmpty {
                SignInList(accounts: toSignIn)
                    .transition(.opacity)
            } else if listing?.isUnavailable == true {
                MessagesUnavailable { await app.refreshListing(key) }
            } else {
                // Rows' shapes while the first page comes, then the rows over them.
                LoadingRows()
                    .padding(.horizontal, listInset)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .wakesListEnd()
        .animation(.smooth(duration: 0.3), value: threads.isEmpty)
        .pullToRefresh(pulled: inboxZeroPull ?? $pulled) {
            let before = Set(app.listings[key]?.threads.map(\.id) ?? [])
            await app.refreshListing(key)
            return (app.listings[key]?.threads ?? []).count { !before.contains($0.id) }
        }
        .senderGroupAlerts(key)
        .snoozesThread($snoozing, app: app)
        // MARK: Selection: the actions' bar where the tab bar was (at the list's foot beside a thread).
        .selectsThreads(in: key, sitsOnTabBar: selectThread == nil)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrolledBarBlur()
        .followsSelectedThread()
        // The whole screen, so Inbox zero behind it is laid out on the screen.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // All inboxes, or an account's Inbox, empty: Inbox zero, as the Inbox tab shows it.
            if key.mailbox == .inbox, threads.isEmpty, listing?.isListed == true {
                if showsInboxZero { InboxZeroView(pull: inboxZeroPull?.wrappedValue ?? pulled) }
            } else {
                Color.bgList
                    .ignoresSafeArea()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // MARK: Selection: Cancel takes Back's place.
        .navigationBarBackButtonHidden(app.isSelecting(in: key))
        .toolbar {
            if portraitPath == nil { listToolbar(threads) }
        }
        .task(id: key) {
            if DemoLaunch.bool("EmptyBin"), AppModel.bin(of: key.mailbox) != nil {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    emptying = key
                }
            }
            await app.showListing(key)
        }
        // Every account's lists go with a change of Space or of its accounts, and the same
        // folder stays open: listed again.
        .onChange(of: app.listings[key] == nil) { _, isGone in
            if isGone, key.isEveryAccount { Task { await app.showListing(key) } }
        }
        // An account signed in to from here: its mail comes in (a sign-in refreshes inboxes only).
        .onChange(of: app.signedOutAccounts(in: key).count) { before, now in
            guard now < before, key.mailbox != .inbox else { return }
            Task { await app.refreshListing(key) }
        }
        .labelEditing($labelEdit)
        .sheet(item: $labelling) { LabelsSheet(request: $0) }
        .deletesForever($deleting)
        .sortsSender($sorting)
        .emptiesBin($emptying)
    }

    @ToolbarContentBuilder
    private func listToolbar(_ threads: [MailThread]) -> some ToolbarContent {
        if app.isSelecting(in: key) {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation(.smooth(duration: 0.25)) { app.endSelecting() }
                } label: {
                    Label { Text("Cancel") } icon: { Icon(.x) }
                }
            }
            ToolbarItem(placement: .principal) {
                SelectionTitle()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(app.isAllSelected ? "Deselect all" : "Select all") {
                    if app.isAllSelected { app.deselectAll() } else { Task { await app.selectAll() } }
                }
            }
        } else {
            ToolbarItem(placement: .principal) {
                NavTitle(title: Text(title), subtitle: subtitle)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.isSearching = true
                } label: {
                    Label { Text("Search") } icon: { Icon(.search) }
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    moreItems(threads)
                } label: {
                    Label { Text("More") } icon: { Icon(.more) }
                }
                .disabled(isMoreEmpty)
            }
        }
    }

    /// Nothing listed, nothing unread and no label to edit: More has nothing to offer.
    private var isMoreEmpty: Bool {
        if case .label = key.mailbox { return false }
        return (app.listings[key]?.threads ?? []).isEmpty && !app.hasUnread(in: key)
    }

    @ViewBuilder
    private func moreItems(_ threads: [MailThread]) -> some View {
        if !threads.isEmpty {
            Button("Select") { withAnimation(.smooth(duration: 0.25)) { app.beginSelecting(in: key, flat: true) } }
        }
        MarkAllReadButton(key: key)
        if case .label(let id) = key.mailbox, let label = app.labels(key.account).first(where: { $0.id == id }) {
            Divider()
            Button("Edit…") { labelEdit = .rename(label, account: key.account) }
            Button(role: .destructive) { labelEdit = .delete(label, account: key.account) } label: {
                app.account(key.account)?.kind.hasLabels == false ? Text("Delete folder…") : Text("Delete label…")
            }
        }
    }

    /// The mailbox's name: its own, a label's, or All inboxes.
    private var title: String {
        if key == .allInboxes { return String(localized: "All inboxes") }
        // MARK: Mailboxes · every account
        // Its own name, as the mailbox of one account (the subtitle says every account).
        if let title = key.mailbox.title { return String(localized: title) }
        if case .label(let id) = key.mailbox { return app.labels(key.account).first { $0.id == id }?.name ?? app.sharedFolder(id, in: key.account)?.title ?? "" }
        return ""
    }

    /// Under the title: the date (All inboxes, as the Inbox), every account (another
    /// mailbox of them all), what a reminder is, else the account.
    private var subtitle: Text? {
        if key == .allInboxes { return Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day()) }
        if key.isEveryAccount { return Text("All accounts") }
        if key.mailbox == .reminders { return Text("If nobody replies") }
        if case .label(let id) = key.mailbox, let shared = app.sharedFolder(id, in: key.account) { return Text(verbatim: shared.mailbox) }
        return app.account(key.account).map { Text(verbatim: $0.name) }
    }

    /// The threads of the mailbox `key` as its list sets them out.
    static func groups(_ threads: [MailThread], in key: ListingKey, app: AppModel) -> [ThreadGroup] {
        switch key.mailbox {
        case .snoozed, .reminders:
            let sorted = threads.sorted { (app.wakeTime($0.id) ?? $0.date) < (app.wakeTime($1.id) ?? $1.date) }
            return ThreadGroup.group(sorted, as: .upcoming) { app.wakeTime($0.id) ?? $0.date }
        default:
            return ThreadGroup.group(threads, as: .past, date: \.date)
        }
    }
}

#Preview {
    NavigationStack {
        MailboxListView(key: .allInboxes)
    }
    .environment(AppModel.sample())
}
