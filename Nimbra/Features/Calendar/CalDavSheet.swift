import NimbraCore
import SwiftUI

/// What the sheet starts with: the address of the mail account to connect, when it is one's, or
/// the name and the server of the account to sign in to again.
struct CalDavStart: Identifiable {
    let id = UUID()
    var user = ""
    var server = ""
}

/// Connects the calendars of iCloud, Fastmail, Nextcloud or another CalDAV server with a
/// password, which several want made for the app. The server is found from the address;
/// calendars at another organisation's are named before the password goes there.
struct CalDavSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let start: CalDavStart
    @State private var user = ""
    @State private var password = ""
    @State private var server = ""
    /// The server filled in for a name, not typed: it is not another name's, whose password is
    /// not to go there.
    @State private var filled: (server: String, user: String)?
    @State private var showsPassword = false
    @State private var isConnecting = false
    @State private var trouble: String?
    @FocusState private var focus: SecretFocus?

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Connect a CalDAV calendar", leading: .close) { dismiss() }
            ScrollView {
                VStack(spacing: 16) {
                    GroupCard {
                        FieldRow("Email or user name", divider: false) {
                            TextField("Email or user name", text: $user, prompt: Text.fieldPrompt("Required"))
                                .textContentType(.username)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        FieldRow("Password", divider: true) {
                            SecretField(
                                label: "Password", text: $password, revealed: showsPassword, isPassword: true, focus: $focus,
                                hidden: .hidden, shown: .shown
                            )
                            .submitLabel(.go)
                            .onSubmit(connect)
                        } accessory: {
                            Button { showsPassword.toggle() } label: {
                                Icon(.eye)
                                    .foregroundStyle(showsPassword ? Color.accent : Color.textSecondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .padding(-12)
                            .accessibilityLabel(showsPassword ? Text("Hide password") : Text("Show password"))
                        }
                        FieldRow("Server (optional)", divider: true) {
                            TextField("Server (optional)", text: $server, prompt: Text.fieldPrompt("Found from your address"))
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    GroupCard {
                        if let trouble {
                            NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text(verbatim: trouble))
                        } else {
                            NoticeRow(icon: .key, iconColor: .accent, text: Text("iCloud and Fastmail want an app password, made in your account’s security settings. Nimbra keeps it in the Keychain."))
                        }
                    }
                    PrimaryButton(isConnecting ? "Signing in…" : "Connect", action: connect)
                        .disabled(isConnecting || user.isEmpty || password.isEmpty)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isConnecting)
        .onChange(of: user, clearFilled)
        .onAppear {
            user = start.user
            server = start.server
            if !server.isEmpty { filled = (server, user) }
            if !user.isEmpty { focus = .hidden }
        }
    }

    private func clearFilled() {
        guard let filled, filled.user != user else { return }
        if server == filled.server { server = "" }
        self.filled = nil
    }

    private func connect() {
        guard !isConnecting, !user.isEmpty, !password.isEmpty else { return }
        isConnecting = true
        trouble = nil
        Task {
            let error = await app.connectCalDav(user: user.trimmingCharacters(in: .whitespaces), password: password, server: server.trimmingCharacters(in: .whitespaces))
            isConnecting = false
            guard let error else { return dismiss() }
            withAnimation(.smooth) { trouble = error.signInWords }
            // Typed in, a second tap says that the server is theirs.
            if case .Elsewhere(let found) = error {
                server = found
                filled = (found, user)
            }
        }
    }
}
