import Accessibility
import SwiftUI

/// Settings › Account's Sign in again for an account with its own servers whose password
/// stopped working: a new password, checked with both servers (`updateImapPassword`), as
/// 10 · IMAP setup asks for it. A Fastmail account whose API token was revoked or expired
/// takes a new token instead, and another JMAP account its password or an API key
/// (`updateJmapToken` for both). A refused password or token
/// keeps the old one and says so here. Also the first sign-in of an account that came from a
/// computer (`isFirst`, `ReconnectSignInSheet`).
struct ImapSignInAgain: View {
    let account: Account
    /// Its first sign-in on this iPhone (it came from a computer): nothing stopped working.
    var isFirst = false
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var password = ""
    @State private var showsPassword = false
    @State private var isChecking = false
    @State private var refusal: PasswordRefusal?
    @FocusState private var focus: SecretFocus?

    var body: some View {
        if !isFirst { SectionHeader("SIGN IN AGAIN") }
        GroupCard {
            FieldRow(label, divider: false) {
                SecretField(
                    label: label, text: $password, revealed: showsPassword,
                    isPassword: !isToken, focus: $focus, hidden: .hidden, shown: .shown
                )
                .submitLabel(.go)
                .onSubmit(submit)
            } accessory: {
                Button {
                    showsPassword.toggle()
                } label: {
                    Icon(.eye)
                        .foregroundStyle(showsPassword ? Color.accent : Color.textSecondary)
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
            GroupCard {
                NoticeRow(
                    icon: .key, iconColor: .accent,
                    text: isFirst
                        ? Text("Fastmail signs in with an API token, not your password. Make one in Fastmail’s settings and give it Mail access, and Email submission so Nimbra can send.")
                        : Text("Fastmail stopped taking this account’s API token. Make a new one with Mail access, and Email submission so Nimbra can send."),
                    textColor: .textSecondary,
                    link: (title: "Make an API token", label: "Make an API token in Fastmail’s settings", url: ImapSetup.fastmailTokens)
                )
            }
            GroupFootnote("The token is kept in the Keychain on this iPhone.")
        } else if isFirst {
            GroupFootnote(account.kind == .jmap
                ? "This server has JMAP. Sign in with your password, or an app password or API key if your mail service makes them. It is kept in the Keychain on this iPhone."
                : "With two-step sign-in on, use an app password. It is kept in the Keychain on this iPhone.")
        } else if account.kind == .jmap {
            GroupFootnote("The server stopped taking this account’s password. Enter it again, or an app password or API key if your mail service makes them. It is kept in the Keychain on this iPhone.")
        } else {
            GroupFootnote("The server stopped taking this account’s password. Enter the new one, or an app password. It is kept in the Keychain on this iPhone.")
        }

        PrimaryButton(isChecking ? "Checking…" : "Sign in", action: submit)
            .disabled(isChecking || password.isEmpty)
            .padding(.top, 8)
    }

    /// A Fastmail account signs in with an API token, not a password.
    private var isToken: Bool { account.kind == .jmap && account.isFastmail }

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
        focus = nil
        isChecking = true
        Task {
            let refused = account.kind == .jmap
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
            if !voiceOver { focus = showsPassword ? .shown : .hidden }
        }
    }
}
