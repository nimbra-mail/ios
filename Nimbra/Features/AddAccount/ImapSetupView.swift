import Accessibility
import AuthenticationServices
import NimbraCore
import SwiftUI

/// 10 · IMAP setup: the address and password; Finding servers while Nimbra looks for them
/// and checks the password; the Servers typed in when they cannot be found; and what went
/// wrong (Error). An address with a JMAP server (Fastmail's) takes an API token in the
/// password's place, with where to make one; a password (IMAP) stays a choice.
///
/// The Gmail form (`gmail`) asks for the address and an app password, with where to make
/// one, while Google's sign-in is closed to new accounts; Google sign-in stays under it for
/// those who signed in with Google before.
struct ImapSetupView: View {
    /// The Gmail form, with an app password.
    let gmail: Bool
    /// The bar's button; nil on its own in the sheet, which a swipe closes.
    let leading: SheetNavBar.Leading?
    /// Back to the providers, or closing the sheet.
    let leave: () -> Void
    /// The account was added.
    let done: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var setup: ImapSetup
    @State private var showsPassword = false
    @FocusState private var focus: Field?

    init(gmail: Bool = false, leading: SheetNavBar.Leading?, leave: @escaping () -> Void, done: @escaping () -> Void) {
        self.gmail = gmail
        self.leading = leading
        self.leave = leave
        self.done = done
        _setup = State(initialValue: ImapSetup(gmail: gmail))
    }

    /// The address was listed already when Sign in was tapped (so being listed says nothing).
    @State private var listedBefore = false

    /// The address is among the accounts.
    private var isListed: Bool {
        let address = setup.email.trimmingCharacters(in: .whitespaces).lowercased()
        return app.accounts.contains { $0.email.lowercased() == address }
    }

    /// The account was added (it is listed now): its first mail is loading before the sheet
    /// closes.
    private var isLoadingMail: Bool { isListed && !listedBefore }

    private enum Field: Hashable {
        case email, password, passwordShown, incomingHost, incomingPort, outgoingHost, outgoingPort, username
    }

    var body: some View {
        page
            // Another organization's JMAP server: asked before the password goes to it.
            .alert(
                setup.confirmingHost.map { Text("Use \($0.name)?") } ?? Text(verbatim: ""),
                isPresented: Binding(get: { setup.confirmingHost != nil }, set: { if !$0 { setup.confirmingHost = nil } }),
                presenting: setup.confirmingHost
            ) { host in
                Button("Use \(host.name)") { Task { await setup.useForeignHost(host, with: app) } }
                Button("Cancel", role: .cancel) {}
            } message: { host in
                Text(verbatim: host.message)
            }
    }

    /// The page. Apart from `body`, whose alert would make this one expression too long for
    /// the compiler.
    private var page: some View {
        VStack(spacing: 0) {
            if let leading = setup.step == .servers ? .back : leading {
                SheetNavBar(gmail ? "Gmail" : "Another address", leading: leading) {
                    if setup.step == .servers { withAnimation(.smooth) { setup.backToForm() } } else { leave() }
                }
                .padding(.top, 10)
            } else {
                NavTitle(title: gmail ? Text("Gmail") : Text("Another address"))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
            }
            if setup.isChecking || setup.isDone {
                // Signing in, then the first mail: no fields to look at meanwhile, nor
                // while the sheet closes. A refusal brings the form back with what went
                // wrong.
                SigningInView(email: setup.email.trimmingCharacters(in: .whitespaces), isLoadingMail: isLoadingMail, usesToken: setup.usesToken)
                    .transition(.opacity)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        switch setup.step {
                        case .form: form
                        case .servers: servers
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 40)
                    .animation(.smooth, value: setup.notice)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.3), value: setup.isChecking || setup.isDone)
        .onChange(of: setup.isDone) { _, isDone in
            if isDone { done() }
        }
        .onChange(of: setup.notice) { _, notice in
            announce(notice)
        }
        .onChange(of: setup.isChecking) { _, checking in
            if checking { listedBefore = isListed }
        }
        .onChange(of: focus) { old, new in
            // The address is typed: ask whether it has a JMAP server (Fastmail's, say).
            if old == .email, new != .email { Task { await setup.lookUpJmap(with: app) } }
        }
        .onAppear {
            focus = .email
            #if DEBUG
            // `-ImapDemo certificate` (with `-Present other-address`): servers whose
            // certificate is for another name, and the offer to use it, for screenshots.
            // `-ImapDemo signing-in`: the page shown while it signs in.
            if DemoLaunch.string("ImapDemo") == "signing-in" {
                setup.email = "ana@gmail.com"
                setup.notice = .checking
                focus = nil
            }
            if DemoLaunch.string("ImapDemo") == "certificate" {
                setup.email = "ana@studio.example"
                setup.password = "demo-password"
                setup.enterServers()
                setup.incoming.host = "mail.studio.example"
                setup.outgoing.host = "smtp.studio.example"
                focus = nil
                Task { await setup.submit(with: app) }
            }
            #endif
        }
        // A certificate for another name: the Mac's offer, asked before it is used.
        .alert(
            setup.confirming.map { Text("Use \($0.name)?") } ?? Text(verbatim: ""),
            isPresented: Binding(get: { setup.confirming != nil }, set: { if !$0 { setup.confirming = nil } }),
            presenting: setup.confirming
        ) { offer in
            Button("Use \(offer.name)") { Task { await setup.useCertificateName(offer, with: app) } }
            Button("Cancel", role: .cancel) {}
        } message: { offer in
            Text(verbatim: offer.message)
        }
    }

    // MARK: Address and password

    @ViewBuilder
    private var form: some View {
        GroupCard {
            FieldRow("Email", divider: false) {
                TextField("Email", text: $setup.email, prompt: Text.fieldPrompt(verbatim: gmail ? "name@gmail.com" : "name@example.com"))
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focus = secretFocus }
            }
            secretRow
        }
        .opacity(setup.isChecking ? 0.5 : 1)
        .disabled(setup.isChecking)

        if let notice = setup.notice {
            noticeCard(notice)
        }
        if gmail {
            if setup.notice == nil { appPasswordHelp }
        } else if setup.usesToken {
            tokenHelp
        } else if setup.usesJmapPassword, setup.notice == nil {
            GroupFootnote("This server has JMAP. Sign in with your password, or an app password or API key if your mail service makes them. It is kept in the Keychain on this iPhone.")
        } else if setup.notice == nil {
            GroupFootnote("With two-step sign-in on, use an app password. It is kept in the Keychain on this iPhone.")
        }

        Spacer().frame(height: 8)
        signInButton

        if !setup.isChecking {
            if gmail {
                // For those who signed in with Google before: they take no new place under
                // Google's cap.
                textButton("Use Google sign-in", action: signInWithGoogle)
                    .disabled(app.isSigningIn)
            } else if setup.usesToken {
                textButton("Use a password instead") { setup.choosePassword() }
            } else if setup.usesJmapPassword {
                textButton("Use IMAP instead") { setup.choosePassword() }
            } else {
                if let jmap = setup.jmap, setup.usesPassword {
                    if jmap.fastmail {
                        textButton("Use an API token instead") { setup.chooseToken() }
                    } else {
                        textButton("Use JMAP instead") { setup.chooseToken() }
                    }
                }
                textButton("Enter the servers yourself") {
                    setup.enterServers()
                    focus = .incomingHost
                }
            }
        }
    }

    /// The password, or the API token for an address with a JMAP server: one row, so the
    /// focus stays in it when it turns from one to the other.
    private var secretRow: some View {
        let token = setup.usesToken
        let label: LocalizedStringKey = token ? "API token" : gmail ? "App password" : "Password"
        return FieldRow(label, divider: true) {
            // A token is no password to fill in or save.
            SecretField(
                label: label, text: token ? $setup.token : $setup.password, revealed: showsPassword,
                isPassword: !token, focus: $focus, hidden: .password, shown: .passwordShown,
                prompt: gmail ? "16 letters from Google" : "Required"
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
            .accessibilityLabel(eyeLabel(token: token))
        }
    }

    /// The password's field in use: the dots, or the text once the eye shows it.
    private var secretFocus: Field { showsPassword ? .passwordShown : .password }

    private func eyeLabel(token: Bool) -> Text {
        switch (token, showsPassword) {
        case (true, true): Text("Hide API token")
        case (true, false): Text("Show API token")
        case (false, true): Text("Hide password")
        case (false, false): Text("Show password")
        }
    }

    /// Where Fastmail's token comes from (with a link to its token page), and what it needs
    /// to be allowed.
    @ViewBuilder
    private var tokenHelp: some View {
        GroupCard {
            NoticeRow(
                icon: .key, iconColor: .accent,
                text: Text("Fastmail signs in with an API token, not your password. Make one in Fastmail’s settings and give it Mail access, and Email submission so Nimbra can send."),
                textColor: .textSecondary,
                link: (title: "Make an API token", label: "Make an API token in Fastmail’s settings", url: ImapSetup.fastmailTokens)
            )
        }
        GroupFootnote("The token is kept in the Keychain on this iPhone.")
    }

    /// Why Gmail takes an app password for now, with Google's page for making one and the
    /// help page's steps (as the Mac's Gmail form).
    private var appPasswordHelp: some View {
        GroupCard {
            HStack(alignment: .top, spacing: 12) {
                Icon(.key)
                    .foregroundStyle(Color.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Google is still reviewing Nimbra")
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.textPrimary)
                    Text("Until then, add Gmail with an app password. It takes a minute and needs 2-Step Verification on.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Side by side, or one under the other where they are too long for that.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 20) { helpLinks }
                        VStack(alignment: .leading, spacing: 4) { helpLinks }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
    }

    /// Google's page for making an app password, and the help page's steps.
    @ViewBuilder
    private var helpLinks: some View {
        helpLink("Make an app password", url: ImapSetup.googleAppPasswords)
        helpLink("Step by step", url: AppPasswordProvider.google.helpURL)
    }

    /// A link in the Gmail callout: a 44 pt target, opened in the browser.
    private func helpLink(_ title: LocalizedStringKey, url: URL) -> some View {
        Link(destination: url) {
            Text(title)
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.accent)
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -10)
    }

    /// Google's own page, for an account that signed in with Google before.
    private func signInWithGoogle() {
        Task {
            if await app.signIn(with: .google, authenticate: webAuthenticationSession.authenticator) {
                done()
            }
        }
    }

    private func textButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(title) {
            withAnimation(.smooth) { action() }
        }
        .nimbraText(.bodyMedium)
        .foregroundStyle(Color.accent)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    // MARK: Servers

    @ViewBuilder
    private var servers: some View {
        if let notice = setup.notice {
            noticeCard(notice)
        }
        SectionHeader("INCOMING (IMAP)")
        serverCard($setup.incoming, host: .incomingHost, port: .incomingPort)
        SectionHeader("OUTGOING (SMTP)")
        serverCard($setup.outgoing, host: .outgoingHost, port: .outgoingPort)
        GroupCard {
            FieldRow("User name", divider: false) {
                TextField(
                    "User name", text: $setup.username,
                    prompt: setup.asksICloudAddress ? Text.fieldPrompt(verbatim: "you@icloud.com") : Text.fieldPrompt("Usually your address")
                )
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.go)
                    .onSubmit(submit)
            }
        }
        .padding(.top, 8)
        Spacer().frame(height: 4)
        signInButton
    }

    private func serverCard(_ server: Binding<ServerFields>, host: Field, port: Field) -> some View {
        GroupCard {
            FieldRow("Server", divider: false) {
                TextField("Server", text: server.host, prompt: Text.fieldPrompt(verbatim: server.wrappedValue.suggestion))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: host)
                    .submitLabel(.next)
                    .onSubmit { focus = port }
            }
            FieldRow("Port", divider: true) {
                TextField("Port", value: server.port, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .focused($focus, equals: port)
            }
            PickerRow(title: "Security", value: Text(Self.title(server.wrappedValue.security)), selection: server.security) {
                Text(Self.title(.tls)).tag(ServerSecurity.tls)
                Text(Self.title(.startTls)).tag(ServerSecurity.startTls)
            }
        }
        .opacity(setup.isChecking ? 0.5 : 1)
        .disabled(setup.isChecking)
    }

    // MARK: Shared

    private var signInButton: some View {
        PrimaryButton(setup.isChecking ? "Checking…" : "Sign in", action: submit)
            .disabled(!setup.canSubmit)
    }

    private func noticeCard(_ notice: ImapSetup.Notice) -> some View {
        GroupCard {
            switch notice {
            case .checking:
                NoticeRow(
                    icon: .loader, iconColor: .accent,
                    text: setup.usesToken ? Text("Checking the API token…") : Text("Finding the servers and checking the password…"),
                    textColor: .textSecondary, spins: true
                )
            case .useToken:
                NoticeRow(icon: .key, iconColor: .accent, text: Text("This address signs in with an API token instead of a password."))
            case .notFound:
                NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text("Nimbra could not find this account’s servers. Check them below."))
            case .failed(let message):
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: message))
            case .refused(let refusal):
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: refusal.message), link: refusal.appPasswordLink)
            case .certificate(let offer):
                NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text(verbatim: offer.message))
                useButton(offer.name) { setup.confirming = offer }
            case .foreignHost(let host):
                NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text(verbatim: host.message))
                useButton(host.name) { setup.confirmingHost = host }
            }
        }
        .transition(.opacity)
    }

    /// Under a notice that offers a server: asks again about using it.
    private func useButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Use \(name)")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.leading, 48)
        .padding(.trailing, 16)
        .padding(.top, -10)
        .padding(.bottom, 4)
    }

    private func submit() {
        guard setup.canSubmit else { return }
        focus = nil
        Task {
            await setup.submit(with: app)
            // VoiceOver reads the notice instead, which moving the focus would cut off.
            if setup.step == .form, !voiceOver {
                switch setup.notice {
                case .refused?, .useToken?: focus = secretFocus
                default: break
                }
            } else if setup.asksICloudAddress, setup.username.isEmpty, !voiceOver {
                // An iCloud+ custom domain: its iCloud address goes in the User name.
                focus = .username
            }
        }
    }

    private func announce(_ notice: ImapSetup.Notice?) {
        let words: String
        switch notice {
        case .notFound?: words = String(localized: "Nimbra could not find this account’s servers. Check them below.")
        case .failed(let message)?: words = message
        case .refused(let refusal)?: words = refusal.message
        case .useToken?: words = String(localized: "This address signs in with an API token instead of a password.")
        case .certificate(let offer)?: words = offer.message
        case .foreignHost(let host)?: words = host.message
        case .checking?, nil: return
        }
        AccessibilityNotification.Announcement(words).post()
    }

    private static func title(_ security: ServerSecurity) -> LocalizedStringKey {
        switch security {
        case .tls: "SSL/TLS"
        case .startTls: "STARTTLS"
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        ImapSetupView(leading: .back, leave: {}, done: {})
            .presentationBackground(Color.surfaceRaised)
            .presentationDragIndicator(.visible)
    }
    .environment(AppModel.sample())
}
