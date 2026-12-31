import SwiftUI

/// The inbox's top bar (02 · Inbox), drawn by the header row over the Inbox's stack
/// (`InboxHeaderRow`) so its glass morphs into a thread's: the account on the left, the
/// title with today's date in the middle (14 · Offline: what waits, in amber), search and
/// more (All or Unread, Mark all as read) on the right.
enum InboxToolbar {
    /// The calendar on the iPhone, where the bar has the folders and the accounts. Elsewhere the
    /// account's menu: All inboxes (with more than one account) and the accounts, the calendar,
    /// Add account and Settings.
    struct Account: View {
        @Environment(AppModel.self) private var app
        var didSelect: () -> Void = {}
        @Environment(\.barNamesFolder) private var isOnPhone

        var body: some View {
            if isOnPhone {
                CalendarButton()
            } else {
                menu
            }
        }

        private var menu: some View {
            Menu {
                Picker(selection: shown) {
                    if app.spaceAccounts.count > 1 {
                        Text("All inboxes").tag(Shown.all)
                    }
                    ForEach(app.spaceAccounts) { account in
                        Text(verbatim: account.email).tag(Shown.account(account.id))
                    }
                } label: {
                    Text("Account")
                }
                Button("Calendar") { app.openCalendar() }
                Button("Add account") { app.addingAccount = .providers }
                // MARK: Settings
                Button("Settings") { app.showsSettings = true }
            } label: {
                AccountGlyph()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Accounts"))
        }

        /// What the Inbox lists: every account's, or one account's.
        private enum Shown: Hashable {
            case all
            case account(Nimbra.Account.ID)
        }

        private var shown: Binding<Shown?> {
            Binding {
                if app.isInboxMerged { return .all }
                return app.shownAccountID.map(Shown.account)
            } set: { picked in
                switch picked {
                case .all:
                    app.reconnecting = []
                    app.inboxMergesAccounts = true
                    didSelect()
                case .account(let id):
                    app.inboxMergesAccounts = false
                    app.shownAccountID = id
                    didSelect()
                case nil:
                    break
                }
            }
        }
    }

    /// Mailboxes' account menu, the Inbox's avatar in the same place: Add account and
    /// Settings (the accounts themselves are listed under it).
    struct AccountActions: View {
        @Environment(AppModel.self) private var app
        @Environment(\.barNamesFolder) private var isOnPhone

        var body: some View {
            if isOnPhone {
                CalendarButton()
            } else {
                menu
            }
        }

        private var menu: some View {
            Menu {
                Button("Calendar") { app.openCalendar() }
                Button("Add account") { app.addingAccount = .providers }
                // MARK: Settings
                Button("Settings") { app.showsSettings = true }
            } label: {
                AccountGlyph()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Account and settings"))
        }
    }

    /// The calendar, with a dot while an invitation waits for an answer. Settings is last in
    /// More.
    private struct CalendarButton: View {
        @Environment(AppModel.self) private var app

        var body: some View {
            let waiting = app.calendarWaiting
            Button { app.openCalendar() } label: {
                ChromeIcon(icon: .calendar)
                    .overlay(alignment: .topTrailing) {
                        if waiting > 0 {
                            Circle().fill(Color.accent).frame(width: 8, height: 8).padding(9)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(waiting > 0 ? Text("Calendar, \(waiting) invitations to answer") : Text("Calendar"))
        }
    }

    /// The account's picture, as large as the glass it sits on (Back's on a thread); the
    /// initials keep the size they had at 36 pt.
    struct AccountGlyph: View {
        @Environment(AppModel.self) private var app
        /// The header avatar's initials (Figma: 13.5 pt).
        private static let initialsSize: CGFloat = 13.5

        var body: some View {
            Group {
                if let account = app.account {
                    AccountAvatar(account: account, size: FloatingChrome.itemSize, initialsSize: Self.initialsSize)
                } else {
                    AvatarView(person: Person(name: "", email: ""), size: FloatingChrome.itemSize, initialsSize: Self.initialsSize)
                }
            }
            .contentShape(.circle)
        }
    }

    /// "Inbox" over today's date, or over what waits while offline.
    struct Title: View {
        var wrapsAtAccessibilitySizes = false
        @Environment(AppModel.self) private var app
        @Environment(\.phoneTabBar) private var tabBar
        @Environment(\.barNamesFolder) private var barNamesFolder

        /// Whose mail it is, when the bar's round button chooses: the account picked, or the
        /// Space for all of its accounts. One of them only: there is little room.
        private var whose: String? {
            guard tabBar?.hasAccounts == true else { return nil }
            if app.accountStop != 0, let account = app.account { return app.distinctName(account) }
            return app.shownSpace?.name ?? String(localized: "All accounts")
        }

        /// The account picked, or every one.
        private var accountName: String {
            if app.isInboxMerged { return String(localized: "All accounts") }
            // The account shown is still the last Space's.
            if app.isInEmptySpace { return "" }
            return app.account.map(app.distinctName) ?? ""
        }

        /// The Space, or without Spaces the account.
        private var owner: String { app.shownSpace?.name ?? accountName }

        private var ownerDetail: Text {
            if app.shownSpace != nil, !accountName.isEmpty { return Text(verbatim: accountName) }
            return Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
        }

        var body: some View {
            if barNamesFolder {
                // MARK: The bar names the folder: here, whose it is.
                NavTitle(
                    title: Text(verbatim: owner), subtitle: app.connectionSubtitle.map { Text(verbatim: $0) } ?? ownerDetail,
                    subtitleColor: app.connectionSubtitle == nil ? .textTertiary : .accentAmber, wrapsAtAccessibilitySizes: wrapsAtAccessibilitySizes
                )
            } else if let subtitle = app.connectionSubtitle {
                NavTitle(title: Text("Inbox"), subtitle: Text(verbatim: subtitle), subtitleColor: .accentAmber, wrapsAtAccessibilitySizes: wrapsAtAccessibilitySizes)
            } else if let whose {
                NavTitle(title: Text("Inbox"), subtitle: Text(verbatim: whose), wrapsAtAccessibilitySizes: wrapsAtAccessibilitySizes)
            } else {
                NavTitle(title: Text("Inbox"), subtitle: Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day()), wrapsAtAccessibilitySizes: wrapsAtAccessibilitySizes)
            }
        }
    }

    /// Search, on the glass a thread's Star takes.
    struct Search: View {
        @Environment(AppModel.self) private var app

        var body: some View {
            Button {
                app.isSearching = true
            } label: {
                ChromeIcon(icon: .search)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Search"))
        }
    }

    /// The cover uses the system's individually spaced side toolbar items, as Mailboxes does.
    struct SideActions: ToolbarContent {
        @Environment(AppModel.self) private var app

        var body: some ToolbarContent {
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
                    MoreItems()
                } label: {
                    Label { Text("More") } icon: { Icon(.more) }
                }
            }
        }
    }

    /// More, on the glass a thread's More takes.
    struct More: View {
        var body: some View {
            Menu {
                MoreItems()
            } label: {
                ChromeIcon(icon: .more)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
        }
    }

    /// The inbox's filter and actions, shared by its header and native toolbar.
    private struct MoreItems: View {
        @Environment(AppModel.self) private var app
        @Environment(\.barNamesFolder) private var isOnPhone

        var body: some View {
            @Bindable var app = app
            Picker(selection: $app.inboxFilter) {
                ForEach(InboxFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            } label: {
                Text("Show")
            }
            .pickerStyle(.inline)
            // Not while accounts to sign in to are listed in the mail's place: it isn't in sight.
            if app.inboxAccountsToSignIn.isEmpty {
                if let key = app.inboxKey, !app.selectableThreads(in: key).isEmpty {
                    Button("Select") { app.beginSelecting(in: key) }
                }
                if let key = app.inboxKey { MarkAllReadButton(key: key) }
            }
            // MARK: Settings, where the calendar has the corner.
            if isOnPhone {
                Divider()
                Button("Settings") { app.showsSettings = true }
            }
        }
    }
}
