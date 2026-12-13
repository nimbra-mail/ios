import SwiftUI

/// 08 · Settings · Notifications: whether new mail notifies, with a sound, the badge, which
/// accounts notify, and the buttons a notification shows (the Mac's Notification buttons). What is notified is Notifications' own work; this screen keeps
/// the switches (the engine's preferences, and `notifies` for each account).
struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var app
    /// The buttons shown, as kept (`notificationButtons`, not observed: the app's defaults).
    @State private var buttons = NotificationButton.standard

    var body: some View {
        SettingsScreen(title: Text("Notifications")) {
            GroupCard {
                SettingsToggleRow(title: Text("Notify me about new mail"), icon: .bell, divider: false, isOn: app.preference(\.notifications))
                SettingsToggleRow(title: Text("Play a sound"), icon: .bell, isOn: app.preference(\.notificationSound))
                    .disabled(!app.preferences.notifications)
                SettingsToggleRow(title: Text("Badge app icon"), icon: .inbox, isOn: app.preference(\.badge))
            }
            GroupFootnote("One for each new conversation in your inboxes, with the sender and subject. Blocked senders never notify.")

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
}
