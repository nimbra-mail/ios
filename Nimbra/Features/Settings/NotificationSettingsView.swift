import SwiftUI

/// 08 · Settings · Notifications: whether new mail notifies, about which folders (the Mac's
/// Notify about), with a sound, the badge, which accounts notify, and the buttons a
/// notification shows (the Mac's Notification buttons). What is notified is Notifications'
/// own work; this screen keeps the switches (the engine's preferences, and `notifies` for
/// each account).
struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var app
    /// The buttons shown, as kept (`notificationButtons`, not observed: the app's defaults).
    @State private var buttons = NotificationButton.standard

    var body: some View {
        SettingsScreen(title: Text("Notifications")) {
            GroupCard {
                SettingsToggleRow(title: Text("Notify me about new mail"), icon: .bell, divider: false, isOn: app.preference(\.notifications))
                // The Mac's Notify about: mail a filter files away is in a folder, not the inbox.
                SettingsMenuRow(
                    title: Text("Notify about"), icon: .folder, options: FoldersChoice.allCases,
                    selection: Binding { FoldersChoice(allFolders: app.preferences.notifyAllFolders) } set: { choice in
                        Task { await app.setPreference(\.notifyAllFolders, choice.allFolders) }
                    }
                ) { Text($0.label) }
                .disabled(!app.preferences.notifications)
                SettingsToggleRow(title: Text("Play a sound"), icon: .bell, isOn: app.preference(\.notificationSound))
                    .disabled(!app.preferences.notifications)
                if app.preferences.notifications && app.preferences.notificationSound {
                    SettingsMenuRow(
                        title: Text("Notification sound"), icon: .bell,
                        options: NotificationSoundOption.allCases,
                        selection: Binding {
                            NotificationSoundOption.from(savedName: app.notificationSoundName)
                        } set: { choice in
                            Task {
                                await app.setNotificationSoundName(choice.rawValue)
                                choice.preview()
                            }
                        }
                    ) { Text($0.label) }
                }
                SettingsToggleRow(title: Text("Badge app icon"), icon: .inbox, isOn: app.preference(\.badge))
                // What the number counts: mail a filter files away is in a folder, not the inbox.
                SettingsMenuRow(
                    title: Text("Badge counts"), icon: .folder, options: FoldersChoice.allCases,
                    selection: Binding { FoldersChoice(allFolders: app.preferences.badgeAllFolders) } set: { choice in
                        Task { await app.setPreference(\.badgeAllFolders, choice.allFolders) }
                    }
                ) { Text($0.label) }
                .disabled(!app.preferences.badge)
            }
            GroupFootnote(footnote)

            SectionHeader("FROM")
            GroupCard {
                ForEach(Array(app.accounts.enumerated()), id: \.element.id) { index, account in
                    SettingsToggleRow(
                        title: Text(verbatim: account.name), icon: .mail, divider: index > 0,
                        isOn: Binding { app.notifies(account.id) } set: { on in Task { await app.setNotifies(on, for: account.id) } }
                    )
                }
            }
            .disabled(!app.preferences.notifications)

            SectionHeader("NOTIFICATION BUTTONS")
            GroupCard {
                ForEach(Array(NotificationButton.allCases.enumerated()), id: \.element) { index, button in
                    SettingsToggleRow(
                        title: Text(verbatim: SystemNotifier.title(button)), icon: SystemNotifier.icon(button), divider: index > 0,
                        isOn: Binding { buttons.contains(button) } set: { on in
                            app.setNotificationButton(button, on: on)
                            buttons = app.notificationButtons
                        }
                    )
                }
            }
            .disabled(!app.preferences.notifications)
            GroupFootnote("Press a notification to use its buttons without opening Nimbra.")
        }
        .onAppear { buttons = app.notificationButtons }
    }

    /// What notifies and what the badge counts, as Notify about and Badge counts say.
    private var footnote: Text {
        switch (app.preferences.notifyAllFolders, app.preferences.badgeAllFolders) {
        case (false, false):
            Text("One for each new conversation in your inboxes, with the sender and subject. Blocked senders never notify.")
        case (false, true):
            Text("One for each new conversation in your inboxes, with the sender and subject. Blocked senders never notify. The badge counts your own folders and labels too, never Spam, Trash or Sent.")
        case (true, false):
            Text("One for each new conversation in your inboxes and your own folders and labels, with the sender and subject. Never Spam, Trash or Sent, and blocked senders never notify.")
        case (true, true):
            Text("One for each new conversation in your inboxes and your own folders and labels, with the sender and subject. Never Spam, Trash or Sent, and blocked senders never notify. The badge counts your own folders and labels too.")
        }
    }
}
