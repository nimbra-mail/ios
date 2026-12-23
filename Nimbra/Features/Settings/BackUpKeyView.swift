import SwiftUI
import UniformTypeIdentifiers

/// Back up secret key: what the file can do, and the passphrase that locks it, with a warning
/// while there is none. What is typed stays in this screen's memory and goes with it, and the
/// screen is covered in the app switcher.
struct BackUpKeyView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var passphrase = ""
    @State private var isMaking = false
    @State private var file: KeyFile?
    /// The name of the file it was saved as.
    @State private var saved: String?

    var body: some View {
        SettingsScreen(title: Text("Back up secret key")) {
            if let saved {
                GroupCard { NoticeRow(icon: .check, iconColor: .accentMint, text: Text("Saved \(saved).")) }
                PrimaryButton("Done") { dismiss() }
                    .padding(.top, 8)
            } else {
                form
            }
        }
        .coveredInSwitcher()
        .exportsKeyFile($file) { name in
            passphrase = ""
            saved = name
        }
    }

    @ViewBuilder
    private var form: some View {
        GroupFootnote("Anyone with this file can read mail encrypted for you and sign as you. Keep it somewhere safe.")
        GroupCard { SecretRow(label: "Passphrase", text: $passphrase, submit: {}, isOptional: true, focuses: true) }
        GroupFootnote("Protects the file. You’ll need it to import the key again. Leave it empty to save the key without one.")
        if passphrase.isEmpty {
            GroupCard {
                NoticeRow(
                    icon: .shieldAlert, iconColor: .accentAmber,
                    text: Text("Without a passphrase, anyone who gets this file can read your encrypted mail and sign as you.")
                )
            }
        }
        PrimaryButton("Save", action: save)
            .disabled(isMaking || file != nil)
            .padding(.top, 8)
    }

    private func save() {
        guard !isMaking else { return }
        isMaking = true
        let typed = passphrase
        Task {
            file = await app.keyFile(accountID, backup: true, passphrase: typed)
            isMaking = false
        }
    }
}

extension View {
    /// Saves a key to the file the person picks, then lets go of it; `saved` is given the
    /// file's name.
    func exportsKeyFile(_ file: Binding<KeyFile?>, saved: @escaping (String) -> Void) -> some View {
        modifier(KeyFileExporter(file: file, saved: saved))
    }
}

private struct KeyFileExporter: ViewModifier {
    @Binding var file: KeyFile?
    let saved: (String) -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.fileExporter(
            isPresented: isExporting, document: file.map(KeyFileDocument.init), contentType: .data, defaultFilename: file?.name
        ) { result in
            file = nil
            switch result {
            case .success(let url):
                saved(url.lastPathComponent)
            case .failure(let error as CocoaError) where error.code == .userCancelled:
                break
            case .failure:
                app.alert = .failed(String(localized: "The file couldn’t be saved."))
            }
        }
    }

    private var isExporting: Binding<Bool> {
        Binding { file != nil } set: { if !$0 { file = nil } }
    }
}

/// A key's bytes as a document for the system's exporter. Never read back: importing goes
/// through `KeyFile.read`, which holds the file to a size.
private nonisolated struct KeyFileDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let file: KeyFile

    init(_ file: KeyFile) { self.file = file }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: file.bytes)
    }
}
