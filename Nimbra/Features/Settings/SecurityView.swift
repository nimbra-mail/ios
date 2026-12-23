import NimbraCore
import SwiftUI

/// Settings › an account › Security (20 · Security): what it signs and encrypts with, OpenPGP
/// and S/MIME, and what its new messages ask for. An account with both picks which one new mail
/// uses, and its key has a page of its own (`AccountKeyView`).
struct SecurityView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsScreen(title: Text("Security")) {
            // Refused by the Keychain: said, never shown as an account with nothing.
            if let refused = app.keysRefused[accountID] { RefusedText(text: refused) }
            if let account = app.account(accountID), let keys = app.accountKeys[accountID] {
                groups(account, keys)
            }
        }
        .coveredInSwitcher()
        .task { await app.loadKeys(accountID) }
    }

    @ViewBuilder
    private func groups(_ account: Account, _ keys: AccountKeys) -> some View {
        switch (keys.openpgp, keys.certificate) {
        case (let key?, let certificate?):
            SchemeGroup(accountID: accountID, chosen: keys.security.scheme)
            NewMessagesGroup(accountID: accountID, security: keys.security)
            SectionHeader("OPENPGP")
            GroupCard {
                NavigationLink(value: SettingsRoute.accountKey(accountID)) {
                    ListRow(Text("OpenPGP key"), icon: .key, divider: false) {
                        ListRowValue(Text(verbatim: key.shortFingerprint))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            CertificateGroup(account: account, certificate: certificate)
        case (let key?, nil):
            KeyGroup(accountID: accountID, key: key)
            NewMessagesGroup(accountID: accountID, security: keys.security)
            RemoveOwnKeyGroup(account: account) {}
            NoCertificateGroup(accountID: accountID)
        case (nil, let certificate?):
            CertificateGroup(account: account, certificate: certificate)
            NewMessagesGroup(accountID: accountID, security: keys.security)
            NoKeyGroup(account: account)
        case (nil, nil):
            NoKeyGroup(account: account)
            NoCertificateGroup(accountID: accountID)
        }
    }
}

/// The OpenPGP key of an account with a certificate too: its fingerprint, exporting it, and
/// removing it.
struct AccountKeyView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsScreen(title: Text("OpenPGP key")) {
            if let refused = app.keysRefused[accountID] { RefusedText(text: refused) }
            if let account = app.account(accountID), let key = app.accountKeys[accountID]?.openpgp {
                KeyGroup(accountID: accountID, key: key)
                RemoveOwnKeyGroup(account: account) { dismiss() }
            }
        }
        .coveredInSwitcher()
        .task { if app.accountKeys[accountID] == nil { await app.loadKeys(accountID) } }
    }
}

// MARK: Without a key, or a certificate

private struct NoKeyGroup: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @State private var asks = false
    @State private var isMaking = false

    var body: some View {
        SectionHeader("OPENPGP")
        GroupCard {
            Button { asks = true } label: {
                ListRow(Text("Make a key"), icon: .key, divider: false)
            }
            .buttonStyle(.plain)
            NavigationLink(value: SettingsRoute.importKey(account.id)) {
                ListRow(Text("Import a key"), icon: .upload) { ListRowChevron() }
            }
            .buttonStyle(.plain)
        }
        .disabled(isMaking)
        .alert(Text("Make an OpenPGP key?"), isPresented: $asks) {
            Button("Cancel", role: .cancel) {}
            Button("Make key") {
                isMaking = true
                Task {
                    await app.makeKey(account.id)
                    isMaking = false
                }
            }
        } message: {
            Text("Nimbra makes a key for \(account.email) and keeps it in the Keychain on this iPhone. Back it up after, so you don’t lose it.")
        }
        GroupFootnote("Sign your mail and read mail encrypted for you. Make a key, or import yours as an .asc, .gpg or .key file.")
    }
}

private struct NoCertificateGroup: View {
    let accountID: Account.ID

    var body: some View {
        SectionHeader("S/MIME")
        GroupCard {
            NavigationLink(value: SettingsRoute.importCertificate(accountID)) {
                ListRow(Text("Import a certificate"), icon: .upload, divider: false) { ListRowChevron() }
            }
            .buttonStyle(.plain)
        }
        GroupFootnote("Sign your mail and read mail encrypted for you. Import your certificate as a .p12 or .pfx file.")
    }
}

// MARK: What new mail asks for

/// New mail uses: for an account with a key and a certificate only.
private struct SchemeGroup: View {
    let accountID: Account.ID
    let chosen: SecurityScheme?
    @Environment(AppModel.self) private var app

    var body: some View {
        SectionHeader("NEW MAIL USES")
        GroupCard {
            row(.openPgp, divider: false)
            row(.smime, divider: true)
        }
        GroupFootnote("This account has an S/MIME certificate and an OpenPGP key. Pick the one new messages are signed and encrypted with.")
    }

    private func row(_ scheme: SecurityScheme, divider: Bool) -> some View {
        let isChosen = chosen == scheme
        return Button {
            guard !isChosen else { return }
            Task { await app.chooseScheme(scheme, for: accountID) }
        } label: {
            ListRow(Text(verbatim: scheme.name), divider: divider) {
                if isChosen { Icon(.check, size: 18).foregroundStyle(Color.accent) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// New messages: Sign and Encrypt, which every message starts with and Compose can change, and
/// the public key with them (OpenPGP).
private struct NewMessagesGroup: View {
    let accountID: Account.ID
    let security: AccountSecurity
    @Environment(AppModel.self) private var app
    @State private var attaches = false
    /// One change at a time: each keeps both switches.
    @State private var isChanging = false

    private var isOpenPGP: Bool { security.scheme == .openPgp }

    var body: some View {
        SectionHeader("NEW MESSAGES")
        GroupCard {
            SettingsToggleRow(title: Text("Sign"), icon: .shieldCheck, divider: false, isOn: sign)
            SettingsToggleRow(title: Text("Encrypt"), icon: .lock, isOn: encrypt)
            if isOpenPGP {
                SettingsToggleRow(title: Text("Attach my public key"), icon: .key, isOn: attachesKey)
            }
        }
        .onAppear { attaches = app.attachesOwnKey(accountID) }
        GroupFootnote(isOpenPGP
            ? "Only recipients whose OpenPGP key Nimbra has can read encrypted mail. Change it for one message in Compose."
            : "Only recipients with a certificate can read them. Nimbra has a recipient’s certificate once they send you signed mail.")
    }

    private var sign: Binding<Bool> {
        Binding { security.protection.sign } set: { set(sign: $0, encrypt: security.protection.encrypt) }
    }

    private var encrypt: Binding<Bool> {
        Binding { security.protection.encrypt } set: { set(sign: security.protection.sign, encrypt: $0) }
    }

    private var attachesKey: Binding<Bool> {
        Binding { attaches } set: { on in
            attaches = on
            app.setAttachesOwnKey(on, for: accountID)
        }
    }

    private func set(sign: Bool, encrypt: Bool) {
        guard !isChanging else { return }
        isChanging = true
        Task {
            await app.setDefaultProtection(sign: sign, encrypt: encrypt, for: accountID)
            isChanging = false
        }
    }
}

// MARK: The key and the certificate

/// The key's fingerprint, Export public key and Back up secret key, each to a file the person
/// picks.
private struct KeyGroup: View {
    let accountID: Account.ID
    let key: OpenPgpKey
    @Environment(AppModel.self) private var app
    @State private var isMaking = false
    @State private var file: KeyFile?
    /// The name of the file the public key was saved as.
    @State private var saved: String?

    var body: some View {
        SectionHeader("OPENPGP KEY")
        GroupCard {
            FingerprintBlock(fingerprint: key.fingerprint, details: key.details)
            Button(action: export) {
                ListRow(Text("Export public key"), icon: .upload) { ListRowChevron() }
            }
            .buttonStyle(.plain)
            .disabled(isMaking)
            NavigationLink(value: SettingsRoute.backUpKey(accountID)) {
                ListRow(Text("Back up secret key"), icon: .download) { ListRowChevron() }
            }
            .buttonStyle(.plain)
        }
        .exportsKeyFile($file) { saved = $0 }
        GroupFootnote(saved.map { Text("Saved \($0).") }
            ?? Text("Share your public key so people can encrypt mail to you and check your signature."))
    }

    private func export() {
        isMaking = true
        Task {
            file = await app.keyFile(accountID, backup: false)
            isMaking = false
        }
    }
}

private struct RemoveOwnKeyGroup: View {
    let account: Account
    let removed: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        RemoveKeyGroup(
            title: "Remove key", ask: Text("Remove the OpenPGP key for \(account.email)?"),
            footnote: Text("Mail encrypted for it won’t open on this iPhone until you import it again. Back it up first if this is its only copy.")
        ) {
            if await app.removeKey(account.id) { removed() }
        }
    }
}

/// The certificate: whose it is, who issued it and until when, and Remove.
private struct CertificateGroup: View {
    let account: Account
    let certificate: SecurityCertificate
    @Environment(AppModel.self) private var app

    var body: some View {
        SectionHeader("S/MIME CERTIFICATE")
        GroupCard { FactsBlock(certificate.facts, labelWidth: 88) }
        RemoveKeyGroup(
            title: "Remove certificate", ask: Text("Remove the certificate for \(account.email)?"),
            footnote: Text("Mail encrypted for it won’t open on this iPhone until you import it again.")
        ) {
            await app.removeCertificate(account.id)
        }
    }
}

#Preview {
    NavigationStack { SecurityView(accountID: SampleData.work.id) }
        .environment(AppModel.sample())
}
