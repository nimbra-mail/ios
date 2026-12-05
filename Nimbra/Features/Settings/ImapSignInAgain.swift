import Accessibility
import SwiftUI

/// Settings › Account's Sign in again for an account with its own servers whose password
/// stopped working: a new password, checked with both servers (`updateImapPassword`), as
/// 10 · IMAP setup asks for it. A JMAP account (Fastmail's) whose API token was revoked or
/// expired takes a new token instead (`updateJmapToken`). A refused password or token
/// keeps the old one and says so here.
struct ImapSignInAgain: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var password = ""
    @State private var showsPassword = false
    @State private var isChecking = false
    @State private var refusal: PasswordRefusal?
    @FocusState private var isFocused: Bool

    var body: some View {
        SectionHeader("SIGN IN AGAIN")
        GroupCard {
            FieldRow(label, divider: false) {
                Group {
                    if showsPassword {
                        TextField(label, text: $password, prompt: Text.fieldPrompt("Required"))
                    } else {
                        SecureField(label, text: $password, prompt: Text.fieldPrompt("Required"))
                    }
                }
                .textContentType(isToken ? nil : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isFocused)
                .submitLabel(.go)
                .onSubmit(submit)
            } accessory: {
                Button {
                    showsPassword.toggle()
                } label: {
                    Icon(.eye)
                        .foregroundStyle(showsPassword ? Color.accentColor : Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(-12)
                .accessibilityLabel(eyeLabel)
            }
        }
        .opacity(isChecking ? 0.5 : 1)
        .disabled(isChecking)

        if let refusal {
            GroupCard {
                NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text(verbatim: refusal.message), link: refusal.appPasswordLink)
            }
            .transition(.opacity)
        } else if isToken {
            if account.isFastmail {
                GroupCard {
                    NoticeRow(
                        icon: .key, iconColor: .accentColor,
                        text: Text("Fastmail stopped taking this account’s API token. Make a new one with Mail access, and Email submission so Nimbra can send."),
                        textColor: .textSecondary,
                        link: (title: "Make an API token", label: "Make an API token in Fastmail’s settings", url: ImapSetup.fastmailTokens)
                    )
                }
                GroupFootnote("The token is kept in the Keychain on this iPhone.")
            } else {
                GroupFootnote("The server stopped taking this account’s API token. Make a new one in your mail service’s settings and paste it in. It is kept in the Keychain on this iPhone.")
            }
        } else {
            GroupFootnote("The server stopped taking this account’s password. Enter the new one, or an app password. It is kept in the Keychain on this iPhone.")
        }

        PrimaryButton(isChecking ? "Checking…" : "Sign in", action: submit)
            .disabled(isChecking || password.isEmpty)
            .padding(.top, 8)
    }

    /// A JMAP account signs in with an API token, not a password.
    private var isToken: Bool { account.kind == .jmap }

    private var label: LocalizedStringKey { isToken ? "API token" : "Password" }

    private var eyeLabel: Text {
        switch (isToken, showsPassword) {
        case (true, true): Text("Hide API token")
        case (true, false): Text("Show API token")
        case (false, true): Text("Hide password")
        case (false, false): Text("Show password")
        }
    }

    private func submit() {
        guard !password.isEmpty, !isChecking else { return }
        isFocused = false
        isChecking = true
        Task {
            let refused = isToken
                ? await app.updateJmapToken(account.id, token: password)
                : await app.updateImapPassword(account.id, password: password)
            withAnimation(.smooth) { refusal = refused }
            isChecking = false
            guard let refused else {
                password = ""
                return
            }
            AccessibilityNotification.Announcement(refused.message).post()
            // VoiceOver reads the refusal instead, which moving the focus would cut off.
            if !voiceOver { isFocused = true }
        }
    }
}
