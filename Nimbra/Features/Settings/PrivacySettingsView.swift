import ContactsUI
import SwiftUI
import UIKit

/// 08 · Settings · Privacy & Security, as on the Mac: the mail kept on this iPhone and
/// clearing it (the system alert asks first, and says what goes with it), Apple Contacts
/// with its switch and, under it, what keeps it from working with the way to fix it, then
/// what Nimbra keeps and how.
struct PrivacySettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    /// Debug builds ask at launch, for screenshots: `-ClearAlert YES`.
    @State private var confirmsClear = DemoLaunch.bool("ClearAlert")
    /// The system's picker of the cards Nimbra may read, with limited access.
    @State private var picksContacts = false
    /// Anonymous usage counts (`UsageCounts`): on unless turned off.
    @AppStorage(UsageCounts.onKey) private var countsUsage = true

    var body: some View {
        SettingsScreen(title: Text("Privacy & Security")) {
            SectionHeader("MAIL ON THIS IPHONE")
            GroupCard {
                Button { confirmsClear = true } label: {
                    ListRow(Text("Clear mail kept on this iPhone"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose, divider: false)
                }
                .buttonStyle(.plain)
                .disabled(app.isClearingKeptMail)
            }
            GroupFootnote(clearFootnote)

            SectionHeader("CONTACTS")
            GroupCard {
                AppleContactsRow()
                if app.systemContacts.choosesContacts {
                    Button { picksContacts = true } label: {
                        ListRow(Text("Choose contacts"), icon: .users, titleColor: .accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            if app.systemContacts.choosesContacts {
                GroupFootnote("Nimbra reads only the contacts you chose. Choose more, or allow all of them in Settings.")
            }
            if let problem = app.systemContacts.problem {
                problemCard(problem)
            }

            SectionHeader("USAGE")
            GroupCard {
                SettingsToggleRow(title: Text("Anonymous usage counts"), icon: .activity, divider: false, isOn: $countsUsage)
            }
            GroupFootnote("Each time Nimbra opens it sends one count with the app and iOS versions: no ID, no address, nothing about your mail. It tells us how many people use Nimbra.")

            Color.clear.frame(height: 8)
            GroupCard {
                FactRow(
                    icon: .lock, title: Text("Encrypted on this iPhone"),
                    detail: Text("Mail is locked with a key kept only in your Keychain."), divider: false
                )
                FactRow(icon: .key, title: Text("Sign-ins in the Keychain"), detail: Text("Passwords and sign-ins are never written to a file."))
                FactRow(icon: .mail, title: Text("Only what it needs"), detail: Text("Nimbra asks to read, organize and send. Deleting forever asks once."))
                FactRow(
                    icon: .eye, title: Text("Mail is shown safely"),
                    detail: Text("Scripts never run and links open in Safari. Remote images, which can tell senders you opened their mail, are your choice in Settings › Appearance.")
                )
            }
        }
        .task { await app.systemContacts.loadKept() }
        // It reports only the cards added: every card is read again once it closes.
        .contactAccessPicker(isPresented: $picksContacts) { [app] _ in
            Task { @MainActor in await app.systemContactsPickerClosed() }
        }
        // Access may have changed in iOS Settings while the app was away.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { app.systemContacts.refreshAccess() }
        }
        .alert("Clear mail kept on this iPhone?", isPresented: $confirmsClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task { await app.clearKeptMail() }
            }
        } message: {
            if app.appleContactsAreOn {
                Text("Nimbra deletes its copy of your mail from this iPhone. Your mail stays on the server and downloads again as needed. Snoozes and reminders, blocked senders, address suggestions, profile pictures and messages waiting to send from this iPhone are deleted too. What Nimbra keeps from Apple Contacts is deleted too, and Apple Contacts is turned off.")
            } else {
                Text("Nimbra deletes its copy of your mail from this iPhone. Your mail stays on the server and downloads again as needed. Snoozes and reminders, blocked senders, address suggestions, profile pictures and messages waiting to send from this iPhone are deleted too.")
            }
        }
    }

    private var clearFootnote: LocalizedStringKey {
        app.appleContactsAreOn
            ? "Your mail stays on the server and downloads again as needed. What Nimbra keeps from Apple Contacts is deleted too, and Apple Contacts is turned off."
            : "Your mail stays on the server and downloads again as needed."
    }

    /// The app's error callout: what is wrong, then the button that fixes it.
    private func problemCard(_ problem: SystemContacts.Problem) -> some View {
        GroupCard {
            switch problem {
            case .notAllowed:
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text("Nimbra is not allowed to read your contacts. You can allow it in Settings."))
                Button(action: openSettings) {
                    ListRow(Text("Open Settings"), icon: .settings, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
            case .readFailed:
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text("Your contacts could not be read."))
                Button {
                    Task { await app.retrySystemContacts() }
                } label: {
                    ListRow(Text("Try Again"), icon: .reload, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
                .disabled(app.systemContacts.isSyncing)
            case .unavailable:
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text("Apple Contacts is not available on this iPhone."))
            }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

/// The kit's Source Row for Apple Contacts: what it does, or how many cards it reads, and
/// its switch, as on the Mac: it can always be turned off, and on only while iOS has not
/// refused (the message under it says how to allow it). Only "not available" is greyed out.
private struct AppleContactsRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let contacts = app.systemContacts
        let isOn = Binding {
            contacts.isOn
        } set: { on in
            Task { await app.setSystemContactsOn(on) }
        }
        HStack(spacing: 12) {
            Icon(.users).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple Contacts")
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                status
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: isOn) { Text("Apple Contacts") }
                .labelsHidden()
                .tint(Color.accentColor)
                .disabled(contacts.isAsking || contacts.problem == .unavailable)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .accessibilityRepresentation {
            Toggle(isOn: isOn) { Text("Apple Contacts") }
                .accessibilityHint(status)
        }
    }

    /// How many cards are read while it is on and working; otherwise what it does.
    private var status: Text {
        let contacts = app.systemContacts
        guard contacts.isReading, contacts.problem == nil else {
            return Text("Suggests addresses, finds people in search and shows their photos, from the contacts on this iPhone. Nothing is sent anywhere.")
        }
        switch contacts.kept {
        case nil: return Text("Reading your contacts.")
        case 0?: return Text("No contacts with an email address on this iPhone.")
        case let count?: return Text("^[\(count) contact](inflect: true) with an email address.")
        }
    }
}
