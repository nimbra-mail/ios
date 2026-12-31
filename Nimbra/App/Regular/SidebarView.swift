import NimbraCore
import SwiftUI

/// The kit's iPad/Sidebar: Mailboxes with the button that hides it, Search, the accounts
/// (All inboxes first), the account's Split Inbox and mailboxes (or, with All inboxes, every
/// account's), its labels, and Settings at the foot. Picking one shows it in the list.
struct SidebarView: View {
    @Binding var list: ListChoice
    /// Hides the sidebar.
    let hide: () -> Void
    @Environment(AppModel.self) private var app
    @State private var labelEdit: LabelEdit?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            SidebarSearchField { app.isSearching = true }
            // The list runs down to Settings' line, and scrolls its last row clear of it.
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        // MARK: Spaces: a Space with no account offers to add or move one.
                        if app.isInEmptySpace, let space = app.shownSpace {
                            EmptySpaceView(space: space)
                                .padding(.top, 8)
                            templates
                        } else {
                            accounts
                            templates
                            if app.showsEveryAccount {
                                everyAccount
                            } else if let account = app.account {
                                // What is selected takes the account's colour, as on the Mac.
                                sections(of: account)
                                    .environment(\.accountTint, account.tint)
                            }
                        }
                    }
                }
                .contentMargins(.bottom, 8, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .all)
                // MARK: Spaces: a sideways swipe steps, as on the phone's Mailboxes; the switcher,
                // as at the bottom of the Mac's sidebar.
                .stepsSpaces()
                SpaceSwitcher()
                    .padding(.top, 8)
                footer
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .toolbar(.hidden, for: .navigationBar)
        .task { await app.loadTemplates() }
        .task(id: app.accountID) {
            guard let id = app.accountID else { return }
            await app.showMailboxes(id)
        }
        .task(id: app.showsEveryAccount) {
            guard app.showsEveryAccount else { return }
            for account in app.spaceAccounts where account.id != app.accountID {
                await app.showMailboxes(account.id)
            }
        }
        .labelEditing($labelEdit)
        // Another Space shown: its All inboxes, or its account's inbox, where it opened.
        .onChange(of: app.activeSpace) {
            list = app.showsEveryAccount ? .listing(.allInboxes) : .inbox
        }
    }

    private var header: some View {
        HStack {
            Text("Mailboxes")
                .nimbraText(.title)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            GlassIconButton(icon: .sidebar, label: "Hide sidebar", action: hide)
        }
        .padding(.leading, 8)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            SidebarRow(icon: .calendar, title: Text("Calendar"), count: app.calendarWaiting) { app.openCalendar() }
            SidebarRow(icon: .settings, title: Text("Settings")) { app.showsSettings = true }
        }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
    }

    // MARK: Accounts

    @ViewBuilder
    private var accounts: some View {
        if let space = app.shownSpace {
            header("ACCOUNTS · \(space.name.uppercased())")
        } else {
            header("ACCOUNTS")
        }
        if app.spaceAccounts.count > 1 {
            SidebarRow(
                icon: .mail, title: Text("All inboxes"), count: app.allInboxesUnread,
                isSelected: list == .listing(.allInboxes)
            ) {
                app.showsEveryAccount = true
                list = .listing(.allInboxes)
            }
        }
        ForEach(app.spaceAccounts) { account in
            // The account shown is picked too, unless every account's are (All inboxes). Its
            // nickname or full address, cut short with "…" when the sidebar is too narrow
            // for it, and its colour for the selection, as the Mac's sidebar.
            SidebarRow(
                title: Text(verbatim: account.nickname.isEmpty ? account.email : account.nickname), count: app.inboxUnread(account.id),
                isSelected: !app.showsEveryAccount && account.id == app.accountID
            ) {
                app.showsEveryAccount = false
                list = .inbox
                Task {
                    await app.selectAccount(account.id)
                    await app.selectSplit(nil)
                }
            } leading: {
                AccountAvatar(account: account, size: 24, initialsSize: 9)
            }
            .environment(\.accountTint, account.tint)
        }
    }

    // MARK: Templates

    /// The mail templates, apart from the accounts: all of them use the same.
    private var templates: some View {
        SidebarRow(icon: .fileText, title: Text("Templates"), count: app.templates.count, isSelected: list == .templates) {
            list = .templates
        }
        .padding(.top, 8)
    }

    // MARK: Every account

    @ViewBuilder
    private var everyAccount: some View {
        if let space = app.shownSpace {
            header("MAILBOX · \(space.name.uppercased())")
        } else {
            header("MAILBOX · EVERY ACCOUNT")
        }
        ForEach(app.everyAccountMailboxes, id: \.self) { mailbox in
            row(mailbox, key: .every(mailbox), count: app.everyCount(mailbox))
            if mailbox == .snoozed { scheduled(.every) }
        }
    }

    // MARK: The account shown

    @ViewBuilder
    private func sections(of account: Account) -> some View {
        let name = account.name.uppercased()
        if app.hasSplitInbox(account.id) {
            header("INBOX CATEGORIES · \(name)")
            inbox(nil, icon: .inbox, title: Text("Inbox"))
            ForEach(app.splits(account.id)) { category in
                inbox(category, icon: category.icon, title: Text(category.title))
            }
            header("MAILBOX · \(name)")
        } else {
            header("MAILBOX · \(name)")
            inbox(nil, icon: .inbox, title: Text("Inbox"))
        }
        ForEach(app.mailboxes(account.id, in: .mailboxes), id: \.mailbox) { entry in
            row(entry.mailbox, key: ListingKey(account: account.id, mailbox: entry.mailbox), count: app.count(entry.mailbox, in: account.id))
            if entry.mailbox == .snoozed { scheduled(ScheduledList(account: account.id)) }
        }
        let labels = app.labels(account.id)
        if !labels.isEmpty {
            // An IMAP or Microsoft account has folders, as the Mac calls them; Gmail and JMAP labels.
            header(account.kind.hasLabels ? "LABELS · \(name)" : "FOLDERS · \(name)")
            ForEach(LabelTree.nodes(labels)) { node in
                let label = node.label
                let key = ListingKey(account: account.id, mailbox: .label(id: label.id))
                SidebarRow(
                    title: Text(verbatim: node.own), count: app.count(.label(id: label.id), in: account.id),
                    isSelected: list == .listing(key)
                ) {
                    list = .listing(key)
                } leading: {
                    Icon(.tag).foregroundStyle(node.tint)
                        .padding(.leading, 22 * CGFloat(node.depth))
                }
                .contextMenu {
                    Button("Edit…") { labelEdit = .rename(label, account: account.id) }
                    Button { labelEdit = .new(account: account.id, thread: nil, inside: label.name) } label: {
                        account.kind.hasLabels ? Text("New label inside…") : Text("New folder inside…")
                    }
                    Button(role: .destructive) { labelEdit = .delete(label, account: account.id) } label: {
                        account.kind.hasLabels ? Text("Delete label…") : Text("Delete folder…")
                    }
                }
            }
        }
        ForEach(app.sharedMailboxes(account.id)) { mailbox in
            header("SHARED · \(mailbox.name.uppercased())")
            ForEach(mailbox.places) { folder in
                let key = ListingKey(account: account.id, mailbox: .label(id: folder.id))
                SidebarRow(
                    icon: folder.role?.icon ?? .tag, title: Text(verbatim: folder.title), count: app.count(folder, in: account.id),
                    isSelected: list == .listing(key)
                ) {
                    list = .listing(key)
                }
            }
            ForEach(mailbox.folders) { node in
                let key = ListingKey(account: account.id, mailbox: .label(id: node.id))
                SidebarRow(
                    title: Text(verbatim: node.own), count: app.count(.label(id: node.id), in: account.id),
                    isSelected: list == .listing(key)
                ) {
                    list = .listing(key)
                } leading: {
                    Icon(.tag).foregroundStyle(node.tint)
                        .padding(.leading, 22 * CGFloat(node.depth))
                }
            }
        }
    }

    /// The inbox, or one of its split inbox categories.
    private func inbox(_ category: SplitCategory?, icon: NimbraIcon, title: Text) -> some View {
        SidebarRow(
            icon: icon, title: title, count: app.unreadCount(category),
            isSelected: list == .inbox && app.shownSplit == category
        ) {
            list = .inbox
            Task { await app.selectSplit(category) }
        }
    }

    private func row(_ mailbox: Mailbox, key: ListingKey, count: Int) -> some View {
        SidebarRow(
            icon: mailbox.icon, title: mailbox.title.map { Text($0) } ?? Text(verbatim: ""), count: count,
            isSelected: list == .listing(key)
        ) {
            list = .listing(key)
        }
    }

    /// The Send later messages, after Snoozed, only while something waits.
    @ViewBuilder
    private func scheduled(_ scheduled: ScheduledList) -> some View {
        let count = app.scheduled(in: scheduled).count
        if count > 0 {
            SidebarRow(icon: .clockArrowUp, title: Text("Scheduled"), count: count, isSelected: list == .scheduled(scheduled)) {
                list = .scheduled(scheduled)
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        SectionHeader(title, color: .textTertiary)
            .padding(.leading, 8)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}
