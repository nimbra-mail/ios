import SwiftUI

/// The inbox's top bar (02 · Inbox), drawn by the header row over the Inbox's stack
/// (`InboxHeaderRow`) so its glass morphs into a thread's: the account on the left, the
/// title with today's date in the middle (14 · Offline: what waits, in amber), search and
/// more (All or Unread, Mark all as read) on the right.
enum InboxToolbar {
    /// The account's menu: the accounts, Add account and Settings.
    struct Account: View {
        @Environment(AppModel.self) private var app
        /// The header avatar's initials (Figma: 13.5 pt).
        private static let initialsSize: CGFloat = 13.5

        var body: some View {
            @Bindable var app = app
            Menu {
                Picker(selection: $app.shownAccountID) {
                    ForEach(app.accounts) { account in
                        Text(verbatim: account.email).tag(account.id)
                    }
                } label: {
                    Text("Account")
                }
                Button("Add account") { app.addingAccount = .providers }
                // MARK: Settings
                Button("Settings") { app.showsSettings = true }
            } label: {
                // As large as the glass it sits on (Back's on a thread); the initials keep
                // the size they had at 36 pt.
                Group {
                    if let account = app.account {
                        AccountAvatar(account: account, size: FloatingChrome.itemSize, initialsSize: Self.initialsSize)
                    } else {
                        AvatarView(person: Person(name: "", email: ""), size: FloatingChrome.itemSize, initialsSize: Self.initialsSize)
                    }
                }
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Accounts"))
        }
    }

    /// "Inbox" over today's date, or over what waits while offline.
    struct Title: View {
        @Environment(AppModel.self) private var app

        var body: some View {
            // MARK: Sending: offline, the overline says so and how much waits.
            if let subtitle = app.connectionSubtitle {
                NavTitle(title: Text("Inbox"), subtitle: Text(verbatim: subtitle), subtitleColor: .accentAmber)
            } else {
                NavTitle(title: Text("Inbox"), subtitle: Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day()))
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

    /// More: All or Unread, Mark all as read. On the glass a thread's More takes.
    struct More: View {
        @Environment(AppModel.self) private var app

        var body: some View {
            @Bindable var app = app
            Menu {
                // All or only the unread, as the list's filter was.
                Picker(selection: $app.inboxFilter) {
                    ForEach(InboxFilter.allCases) { filter in
                        Text(filter.label).tag(filter)
                    }
                } label: {
                    Text("Show")
                }
                .pickerStyle(.inline)
                Button("Mark all as read") { Task { await app.markAllRead() } }
            } label: {
                ChromeIcon(icon: .more)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
        }
    }
}
