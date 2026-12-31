import NimbraCore
import SwiftUI

/// 08 · Settings: the accounts (Edit puts them in order), how mail is checked, notifications, filters and blocked senders,
/// what follows an email handled,
/// composing (the account new messages come from, undo send, quoting), the swipe actions,
/// the settings backup, appearance, privacy and security, and About.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(Swipes.Key.right) private var swipeRight = Swipes.standard.right
    @AppStorage(Swipes.Key.left) private var swipeLeft = Swipes.standard.left
    @AppStorage(Swipes.Key.leftFull) private var swipeLeftFull = Swipes.standard.leftFull
    @AppStorage(AfterHandling.key) private var afterHandling = AfterHandling.byDefault

    var body: some View {
        SettingsScreen(title: Text("Settings")) {
            HStack(alignment: .lastTextBaseline) {
                SectionHeader("ACCOUNTS")
                if app.allAccounts.count > 1 {
                    NavigationLink(value: SettingsRoute.accountOrder) {
                        Text("Edit")
                            .nimbraText(.subheadMedium)
                            .foregroundStyle(Color.accent)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                    .accessibilityHint(Text("Puts the accounts in order"))
                }
            }
            GroupCard {
                ForEach(Array(app.allAccounts.enumerated()), id: \.element.id) { index, account in
                    NavigationLink(value: SettingsRoute.account(account.id)) {
                        SettingsAccountRow(account: account, divider: index > 0)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: app.addAccountFromSettings) {
                    ListRow(Text("Add account"), icon: .plus, titleColor: .accent, divider: !app.allAccounts.isEmpty, iconSlot: 28)
                }
                .buttonStyle(.plain)
            }
            // MARK: Spaces
            GroupCard {
                NavigationLink(value: SettingsRoute.spaces) {
                    ListRow(Text("Spaces", comment: "Settings: the row and page of Spaces (groups of accounts)."), icon: .layers, divider: false) {
                        if app.hasSpaces { ListRowValue(Text(app.spaces.count, format: .number)) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }

            SectionHeader("MAIL")
            GroupCard {
                SettingsMenuRow(
                    title: Text("Check for mail"), icon: .reload, divider: false,
                    options: CheckInterval.allCases, selection: app.preference(\.checkEverySeconds, CheckInterval.init, \.rawValue)
                ) { Text($0.label) }
                NavigationLink(value: SettingsRoute.notifications) {
                    ListRow(Text("Notifications"), icon: .bell) {
                        ListRowValue(app.preferences.notifications ? Text("On") : Text("Off"))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.filters) {
                    ListRow(Text("Filters"), icon: .sort) {
                        if app.filterCount > 0 { ListRowValue(Text(app.filterCount, format: .number)) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.blockedSenders) {
                    ListRow(Text("Blocked senders"), icon: .ban) {
                        if blockedCount > 0 { ListRowValue(Text(blockedCount, format: .number)) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.keys) {
                    ListRow(Text("Keys"), icon: .key) {
                        if let count = app.keyBook?.count, count > 0 { ListRowValue(Text(count, format: .number)) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            GroupFootnote("Nimbra checks this often while it’s open. When it’s closed, iOS decides when to check.")

            // Beside a list (iPad), the next one always takes its place.
            if UIDevice.current.userInterfaceIdiom == .phone {
                SectionHeader("READING")
                GroupCard {
                    SettingsMenuRow(
                        title: Text("After handling an email"), icon: .done, divider: false,
                        options: AfterHandling.allCases, selection: $afterHandling
                    ) { Text($0.label) }
                }
                GroupFootnote("After Done, Snooze, Move to trash or Report spam.")
            }

            // MARK: Composing, as on the Mac
            SectionHeader("COMPOSING")
            GroupCard {
                let choosesFrom = app.accounts.count > 1
                if choosesFrom { SendFromRow() }
                SettingsMenuRow(
                    title: Text("Undo send"), icon: .undo, divider: choosesFrom, iconSlot: choosesFrom ? 28 : nil,
                    options: UndoSendDelay.allCases, selection: app.preference(\.undoSendSeconds, UndoSendDelay.init, \.rawValue)
                ) { Text($0.label) }
                SettingsToggleRow(
                    title: Text("Quote in replies"), icon: .quote, iconSlot: choosesFrom ? 28 : nil, isOn: app.preference(\.quoteReplies)
                )
                SettingsToggleRow(
                    title: Text("Done after reply or forward"), icon: .check, iconSlot: choosesFrom ? 28 : nil,
                    isOn: app.preference(\.doneAfterAnswer)
                )
            }
            if app.accounts.count > 1 {
                GroupFootnote("Used on All inboxes and for links from other apps. On a single account, its own address is used.")
            }

            // MARK: Swipe Actions, as on the Mac: what a swipe across a conversation's row does
            SectionHeader("SWIPE ACTIONS")
            GroupCard {
                SettingsMenuRow(
                    title: Text("Swipe right"), icon: .next, divider: false,
                    options: SwipeChoice.allCases, selection: $swipeRight
                ) { Text($0.label) }
                SettingsMenuRow(
                    title: Text("Swipe left"), icon: .back,
                    options: SwipeChoice.allCases, selection: $swipeLeft
                ) { Text($0.label) }
                SettingsMenuRow(
                    title: Text("Full swipe left"), icon: .zap,
                    options: SwipeChoice.allCases, selection: $swipeLeftFull
                ) { Text($0.label) }
            }
            GroupFootnote("A full swipe runs the button at the edge.")

            // MARK: Backup, as on the Mac
            BackupGroup()

            SectionHeader("APP")
            GroupCard {
                NavigationLink(value: SettingsRoute.appearance) {
                    ListRow(Text("Appearance"), icon: .moon, divider: false) {
                        ListRowValue(Text(appearance.label))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.privacy) {
                    ListRow(Text("Privacy & Security"), icon: .lock) {
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.about) {
                    ListRow(Text("About"), icon: .info) {
                        ListRowValue(Text(verbatim: Bundle.main.version))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            GroupFootnote("Mail and sign-ins stay on this iPhone, encrypted.")
        }
        // Debug builds start at the end, for screenshots of Backup: `-SettingsAt bottom`.
        .defaultScrollAnchor(DemoLaunch.string("SettingsAt") == "bottom" ? .bottom : nil)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    Label { Text("Close") } icon: { Icon(.x).foregroundStyle(Color.textPrimary) }
                }
            }
        }
    }

    /// Blocked addresses across the accounts (`blockedSenders`, read when Settings opens).
    private var blockedCount: Int {
        app.accounts.reduce(0) { $0 + (app.blockedSenders[$1.id]?.count ?? 0) }
    }
}
