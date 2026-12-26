import NimbraCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Backup, as the Mac's: Export… writes the engine's backup file where the person
/// picks (the system's exporter), Import… reads one (the system's picker), shows what it
/// would do (`BackupReviewSheet`) and imports it once confirmed. Scan a code brings them
/// straight from a computer instead (`PhoneSetupView`). The footnote says what the
/// file holds until one is used, then how it went.
struct BackupGroup: View {
    @Environment(AppModel.self) private var app
    @State private var exported: SettingsBackupFile?
    @State private var exports = false
    @State private var imports = false
    @State private var pending: PendingBackupImport?
    /// How the last export or import went, in place of the footnote.
    @State private var outcome: String?

    var body: some View {
        SectionHeader("BACKUP")
        GroupCard {
            Button(action: export) {
                ListRow(Text("Export…"), icon: .file, divider: false)
            }
            .buttonStyle(.plain)
            Button { imports = true } label: {
                ListRow(Text("Import…"), icon: .folder)
            }
            .buttonStyle(.plain)
            Button { app.setsUpFromComputer = true } label: {
                ListRow(Text("Scan a code"), icon: .scan)
            }
            .buttonStyle(.plain)
        }
        .disabled(app.isBackingUp)
        .fullScreenCover(isPresented: Bindable(app).setsUpOverSettings) {
            PhoneSetupView { outcome = $0 }
        }
        .fileExporter(
            isPresented: $exports, document: exported, contentType: .json,
            defaultFilename: exported?.backup.name ?? NimbraCore.settingsBackupFileName()
        ) { result in
            let name = exported?.backup.name ?? NimbraCore.settingsBackupFileName()
            switch result {
            case .success(let url):
                outcome = String(localized: "Saved as “\(url.lastPathComponent)”. Keep it somewhere safe.")
            case .failure(let error as CocoaError) where error.code == .userCancelled:
                break
            case .failure(let error):
                outcome = String(localized: "“\(name)” could not be saved: \(error.localizedDescription)")
            }
            exported = nil
        }
        .fileImporter(isPresented: $imports, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { pending = await app.reviewSettingsBackup(at: url) }
            case .failure(let error as CocoaError) where error.code == .userCancelled:
                break
            case .failure(let error):
                outcome = String(localized: "It could not be opened: \(error.localizedDescription)")
            }
        }
        .task {
            #if DEBUG
            // `-BackupReview YES`: the review of a sample backup at launch, for screenshots.
            guard DemoLaunch.bool("BackupReview"), pending == nil else { return }
            let review = BackupReview(accounts: ["luan@riangle.com"], added: ["team@example.com"], missing: ["luan@gjokaj.dev"])
            pending = PendingBackupImport(name: NimbraCore.settingsBackupFileName(), bytes: Data(), review: review)
            #endif
        }
        .sheet(item: $pending) { pending in
            BackupReviewSheet(pending: pending) {
                Task {
                    if let done = await app.importSettingsBackup(pending) {
                        outcome = AppModel.importedSentence(pending.name, done)
                    }
                }
            }
        }
        GroupFootnote(outcome.map { Text(verbatim: $0) }
            ?? Text("Preferences, accounts, signatures, addresses and label colors, in one file. Passwords, sign-ins and mail stay out. The file is not encrypted."))
    }

    private func export() {
        Task {
            guard let backup = await app.makeSettingsBackup() else { return }
            exported = SettingsBackupFile(backup: backup)
            exports = true
        }
    }
}

/// The backup's bytes as a document for the system's exporter. Never read back: importing
/// goes through `AppModel.reviewSettingsBackup(at:)`, which holds the file to a size.
struct SettingsBackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let backup: SettingsBackup

    init(backup: SettingsBackup) {
        self.backup = backup
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: backup.bytes)
    }
}
