import NimbraCore
import SwiftUI

/// 08 · Settings · Appearance: the theme (this iPhone's, light or dark, for the whole app)
/// and its colours, what Inbox zero shows (the sun and the moon, or Classic),
/// the layout (the size of mail text, Inbox type, the order of a conversation, the subject's
/// line in a list, account colours, the side of the bar's Spaces button, senders' pictures) and how mail is shown: its original
/// formatting, dark emails, remote images, and when a thread counts as read.
struct AppearanceSettingsView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(ThemeColors.key) private var colors = ThemeColors.nimbra
    @AppStorage(InboxType.key) private var inboxType = InboxType.standard
    @AppStorage(ListLook.accountColorsKey) private var accountColors = ListLook.accountColorsByDefault
    @AppStorage(InboxZeroLook.key) private var inboxZero = InboxZeroLook.byDefault
    @AppStorage(SpaceButtonSide.key) private var spaceButtonSide = SpaceButtonSide.byDefault

    var body: some View {
        SettingsScreen(title: Text("Appearance")) {
            SectionHeader("THEME")
            SegmentedControl(options: Appearance.allCases, selection: $appearance) { Text($0.label) }
            GroupFootnote("System follows your iPhone.")

            SectionHeader("COLORS")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(ThemeColors.allCases) { theme in
                    ThemeTile(colors: theme, sides: sides, isSelected: theme == colors) { colors = theme }
                }
            }
            GroupFootnote("Each comes in light and dark, as Theme picks.")

            SectionHeader("INBOX ZERO")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 14) {
                ForEach(InboxZeroLook.allCases) { look in
                    InboxZeroTile(look: look, isSelected: look == inboxZero) { inboxZero = look }
                }
            }

            SectionHeader("LAYOUT")
            GroupCard {
                SettingsMenuRow(
                    title: Text("Mail text size"), icon: .type, divider: false,
                    options: TextSize.allCases, selection: app.preference(\.textSize)
                ) { Text($0.label) }
                SettingsMenuRow(
                    title: Text("Inbox type"), icon: .star,
                    options: InboxType.allCases, selection: $inboxType
                ) { Text($0.label) }
                SettingsToggleRow(title: Text("Group messages into conversations"), icon: .mail, isOn: app.preference(\.conversations))
                SettingsToggleRow(title: Text("Group mail by sender"), icon: .users, isOn: app.preference(\.groupBySender))
                SettingsToggleRow(title: Text("Newest message first"), icon: .sort, isOn: app.preference(\.newestFirst))
                SettingsToggleRow(title: Text("Subject on its own line"), icon: .list, isOn: app.preference(\.subjectOwnLine))
                // Only a list of several accounts has rows to tell apart.
                if app.accounts.count > 1 {
                    SettingsToggleRow(title: Text("Account colors"), icon: .users, isOn: $accountColors)
                }
                if hasSpaceButton {
                    SettingsMenuRow(
                        title: Text("Spaces button", comment: "Settings › Appearance: which side of the bar the round button for the Spaces is on, Left or Right."), icon: .layers,
                        options: SpaceButtonSide.allCases, selection: $spaceButtonSide
                    ) { Text($0.label) }
                }
                NavigationLink(value: SettingsRoute.profilePictures) {
                    ListRow(Text("Profile Pictures"), icon: .user) {
                        if !app.avatarSources.isEmpty {
                            ListRowValue(app.avatarSources.contains(where: \.enabled) ? Text("On") : Text("Off"))
                        }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            // The size applies to the text of emails only: the rest of the app follows
            // Dynamic Type.
            GroupFootnote("Text size is for the text of emails.")
            GroupFootnote("Replies sit together in one row. Off, the list shows each email on its own. Lists and search then need a connection.")
            GroupFootnote("Conversations with one person or service share one row.")

            SectionHeader("READING")
            GroupCard {
                SettingsToggleRow(title: Text("Show original formatting"), icon: .brush, divider: false, isOn: app.preference(\.originalView))
                SettingsToggleRow(title: Text("Darken emails in dark theme"), icon: .moon, isOn: app.preference(\.darkEmails))
                SettingsToggleRow(title: Text("Load remote images"), icon: .image, isOn: app.preference(\.loadImages))
                SettingsToggleRow(title: Text("Show images in reader mode"), icon: .news, isOn: app.preference(\.readerImages))
                SettingsMenuRow(
                    title: Text("Show attachments"), icon: .clip,
                    options: AttachmentsPlace.allCases, selection: app.preference(\.attachmentsPlace)
                ) { Text($0.label) }
                NavigationLink(value: SettingsRoute.imagesFrom) {
                    ListRow(Text("Always load images from"), icon: .users) {
                        if !app.preferences.imagesFrom.isEmpty {
                            ListRowValue(Text(app.preferences.imagesFrom.count, format: .number))
                        }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                SettingsMenuRow(
                    title: Text("Mark as read"), icon: .eye,
                    options: MarkReadChoice.allCases, selection: app.preference(\.markRead)
                ) { Text($0.label) }
            }
            GroupFootnote("Original formatting shows mail as its sender designed it. Images can tell senders you opened their mail; tracking pixels are never loaded. Senders you trust can always load theirs. Turn off images in reader mode for plain reading: an email with images can still show them.")
        }
    }

    /// The iPhone's bar has its round button (`MainTabView`).
    private var hasSpaceButton: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && (app.hasSpaces || app.accounts.count > 1)
    }

    /// The sides each colour tile shows: both while Theme follows the iPhone.
    private var sides: [Bool] {
        switch appearance {
        case .system: [false, true]
        case .light: [false]
        case .dark: [true]
        }
    }
}
