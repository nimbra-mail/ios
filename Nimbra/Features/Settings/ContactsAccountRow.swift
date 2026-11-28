import AuthenticationServices
import SwiftUI

/// An account's row in Settings › Contacts: its address, what kind of account it is when
/// another has the same address, and where its contacts stand. Until they are connected it
/// offers "Connect … Contacts": the provider's sign-in, or a field for the app password a
/// CardDAV server wants. Once connected, the switch and the status, with Retry after a
/// failed sync.
struct ContactsAccountRow: View {
    let account: Account
    let row: ContactsRow
    /// Another account has the same address: the kind tells them apart.
    let showsKind: Bool
    let divider: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var entersPassword = false
    @State private var password = ""
    @State private var isChecking = false
    @State private var refusal: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AccountAvatar(account: account, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: account.email)
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if let subtitle {
                        subtitle
                            .nimbraText(.footnote)
                            .foregroundStyle(row.status?.isProblem == true ? Color.accentAmber : Color.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                switch row.control {
                case .toggle(let isOn, let isEnabled):
                    Toggle(isOn: binding(isOn)) { Text(verbatim: account.email) }
                        .labelsHidden()
                        .tint(Color.accentColor)
                        .disabled(!isEnabled)
                case .connect:
                    EmptyView()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 50)

            switch row.control {
            case .connect(let service, let withPassword):
                connectButton(service: service, withPassword: withPassword)
                if withPassword, entersPassword {
                    passwordField
                }
            case .toggle:
                EmptyView()
            }
            if row.canRetry {
                Button(action: retry) {
                    ListRow(Text("Retry"), icon: .reload, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .animation(.smooth, value: row)
        .animation(.smooth, value: entersPassword)
    }

    /// The kind when it tells two accounts apart, then the contacts' status.
    private var subtitle: Text? {
        let kind = Text(account.kind.label)
        return switch (showsKind, row.status?.text) {
        case (true, let status?): Text("\(kind) · \(status)")
        case (true, nil): kind
        case (false, let status?): status
        case (false, nil): nil
        }
    }

    private func connectButton(service: String?, withPassword: Bool) -> some View {
        Button {
            connect(withPassword: withPassword)
        } label: {
            ListRow(
                service.map { Text("Connect \($0) Contacts") } ?? Text("Connect Contacts"),
                icon: .link, titleColor: .accentColor
            )
        }
        .buttonStyle(.plain)
        .disabled(app.isSigningIn || isChecking)
    }

    @ViewBuilder
    private var passwordField: some View {
        FieldRow("App password", divider: true) {
            SecureField("App password", text: $password, prompt: Text.fieldPrompt("Required"))
                .textContentType(.password)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(save)
                .task {
                    // Focus once the field is in place: set in the same moment it appears, it is lost.
                    try? await Task.sleep(for: .milliseconds(350))
                    isFocused = true
                }
        } accessory: {
            Button(action: save) {
                isChecking ? Text("Checking…") : Text("Save")
            }
            .nimbraText(.headline)
            .foregroundStyle(Color.accentColor)
            .buttonStyle(.plain)
            .disabled(isChecking || password.isEmpty)
        }
        .opacity(isChecking ? 0.5 : 1)
        .transition(.opacity)
        if let refusal {
            NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text(verbatim: refusal), divider: true)
                .transition(.opacity)
        }
    }

    private func binding(_ isOn: Bool) -> Binding<Bool> {
        Binding {
            isOn
        } set: { on in
            Task { await app.setContactsEnabled(account.id, on) }
        }
    }

    private func connect(withPassword: Bool) {
        if withPassword {
            entersPassword = true
            return
        }
        Task { await app.connectContacts(account.id, authenticate: webAuthenticationSession.authenticator) }
    }

    private func save() {
        guard !password.isEmpty, !isChecking else { return }
        isFocused = false
        isChecking = true
        Task {
            let refused = await app.connectContacts(account.id, appPassword: password)
            withAnimation(.smooth) { refusal = refused }
            if refused == nil {
                password = ""
                entersPassword = false
            }
            isChecking = false
        }
    }

    private func retry() {
        Task { await app.retryContacts(account.id) }
    }
}
