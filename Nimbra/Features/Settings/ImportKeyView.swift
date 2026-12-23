import NimbraCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Import a key (20 · Security · Import key): the account's own secret key, its certificate, or
/// other people's public keys, from a file picked with the system's picker, or a key pasted. What
/// was picked and what is typed stay in this screen's memory and go with it, and the screen is
/// covered in the app switcher. The pasteboard is read only as Paste is tapped.
struct ImportKeyView: View {
    enum Kind: Hashable {
        case key(Account.ID)
        case certificate(Account.ID)
        case publicKeys
    }

    let kind: Kind
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var picked: KeyFile?
    @State private var secret = ""
    /// A certificate's file has a password; a key says so once it is tried.
    @State private var asksSecret = false
    @State private var isPicking = false
    @State private var isImporting = false
    @State private var refused: String?

    var body: some View {
        SettingsScreen(title: title) {
            GroupCard {
                if !isCertificate {
                    Button(action: paste) {
                        ListRow(Text("Paste from clipboard"), icon: .clipboard, divider: false)
                    }
                    .buttonStyle(.plain)
                }
                Button { isPicking = true } label: { fileRow }
                    .buttonStyle(.plain)
            }
            .disabled(isImporting)
            GroupFootnote(isCertificate
                ? "A .p12 or .pfx file with your certificate and its private key."
                : "An .asc, .gpg or .key file, or a key you copied.")
            if asksSecret { secretGroup }
            if let refused { RefusedText(text: refused) }
            PrimaryButton("Import", action: submit)
                .disabled(!canImport)
                .padding(.top, 8)
        }
        .coveredInSwitcher()
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task {
                let file = await Self.read(url)
                take(file, missing: MailError.keyImportMessage(.unreadable, isCertificate ? .smime : .openPgp))
            }
        }
    }

    // MARK: Parts

    private var title: Text {
        switch kind {
        case .key: Text("Import a key")
        case .certificate: Text("Import a certificate")
        case .publicKeys: Text("Import a public key")
        }
    }

    private var isCertificate: Bool {
        if case .certificate = kind { true } else { false }
    }

    private var fileRow: some View {
        ListRow(picked.map { Text(verbatim: $0.name) } ?? Text("Choose a file"), icon: .file, divider: !isCertificate) {
            if picked != nil {
                Icon(.check, size: 18).foregroundStyle(Color.accent)
            } else {
                ListRowChevron()
            }
        }
    }

    @ViewBuilder
    private var secretGroup: some View {
        GroupCard {
            SecretRow(
                label: isCertificate ? "Password" : "Passphrase", text: $secret, submit: submit,
                isOptional: isCertificate, focuses: true
            )
        }
        .disabled(isImporting)
        GroupFootnote(isCertificate
            ? "The password the file was exported with. Nimbra keeps the certificate in the Keychain, never the file or its password."
            : "This key is protected with a passphrase. Nimbra asks for it once and keeps the key in the Keychain, never the file or its passphrase.")
    }

    /// A key's passphrase, once it is known to need one. A certificate's password may be empty.
    private var canImport: Bool {
        picked != nil && !isImporting && (isCertificate || !asksSecret || !secret.isEmpty)
    }

    // MARK: Behaviour

    private func paste() {
        var file = UIPasteboard.general.string.flatMap(KeyFile.armored)
        file?.name = String(localized: "OpenPGP key")
        take(file, missing: String(localized: "There is no key on the clipboard."))
    }

    @concurrent
    private nonisolated static func read(_ url: URL) async -> KeyFile? { KeyFile.read(url) }

    private func take(_ file: KeyFile?, missing: String) {
        guard let file else {
            refused = missing
            return
        }
        picked = file
        secret = ""
        asksSecret = isCertificate
        refused = nil
    }

    private func submit() {
        guard canImport, let file = picked else { return }
        let typed = secret
        isImporting = true
        refused = nil
        Task {
            let result = switch kind {
            case .key(let account): await app.importKey(account, bytes: file.bytes, passphrase: typed)
            case .certificate(let account): await app.importCertificate(account, p12: file.bytes, password: typed)
            case .publicKeys: await app.importPublicKeys(file.bytes)
            }
            isImporting = false
            switch result {
            case .added:
                secret = ""
                dismiss()
            case .needsPassphrase:
                asksSecret = true
            case .refused(let why):
                secret = ""
                refused = why
            }
        }
    }
}
