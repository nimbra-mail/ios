import Foundation
import NimbraCore

/// A settings backup made for the system's file exporter: the engine's bytes (JSON, with no
/// password, token or mail), with what this iPhone keeps itself under `app.ios`
/// (`DevicePreferences`), and the name it is offered under.
nonisolated struct SettingsBackup: Sendable {
    let bytes: Data
    let name: String
}

/// A backup to import, read and reviewed, waiting for the person to confirm: a file picked,
/// or what a computer sent (`PhoneSetupFlow`).
nonisolated struct PendingBackupImport: Identifiable, Sendable {
    let id = UUID()
    /// The file's name, as the sentences say it ("Nimbra Settings.json"); nil from a computer.
    let name: String?
    let bytes: Data
    /// What importing it does: accounts here, added signed out, missing.
    let review: BackupReview
}

/// Settings › Backup, as the Mac's: Export writes the engine's backup file, Import reads one
/// (this app's or a Mac's), says what it would do, and does it once confirmed. The file is
/// untrusted: it is read up to the engine's limit only, and the engine checks every value.
/// The settings this iPhone keeps itself ride along in the file's `app.ios`, which the
/// engine keeps as it is: `DevicePreferences` writes them and checks them when read.
extension AppModel {
    /// The largest file the engine reads as a backup (`backup::MAX_BYTES`).
    nonisolated static let backupMaxBytes = 8 * 1024 * 1024

    /// The backup's bytes and name, or nil (the alert says why). Memory only.
    func makeSettingsBackup() async -> SettingsBackup? {
        guard !isBackingUp else { return nil }
        isBackingUp = true
        defer { isBackingUp = false }
        let device = DevicePreferences(defaults: deviceDefaults)
        let accounts = allAccounts
        let made = await engine(report: true) { engine in
            try device.adding(to: try engine.exportSettings(), accounts: accounts)
        }
        guard let bytes = made else { return nil }
        return SettingsBackup(bytes: bytes, name: NimbraCore.settingsBackupFileName())
    }

    /// Reads the picked file (no more than the engine's limit) and has the engine say what
    /// importing it would do, changing nothing. Nil when it cannot be used: the alert says
    /// why, in the engine's words for a file that is not a backup.
    func reviewSettingsBackup(at url: URL) async -> PendingBackupImport? {
        guard !isBackingUp else { return nil }
        isBackingUp = true
        defer { isBackingUp = false }
        let name = url.lastPathComponent
        let read = await engine(report: true) { engine -> (Data, BackupReview) in
            let bytes = try Self.readBackupFile(url)
            return (bytes, try engine.reviewSettingsBackup(bytes: bytes))
        }
        guard let (bytes, review) = read else { return nil }
        return PendingBackupImport(name: name, bytes: bytes, review: review)
    }

    /// As `reviewSettingsBackup(at:)`, for what a computer sent.
    func reviewReceivedSettings(_ bytes: Data) async -> PendingBackupImport? {
        guard !isBackingUp else { return nil }
        isBackingUp = true
        defer { isBackingUp = false }
        guard let review = await engine(report: true, work: { try $0.reviewSettingsBackup(bytes: bytes) }) else { return nil }
        return PendingBackupImport(name: nil, bytes: bytes, review: review)
    }

    /// Imports a reviewed backup, then reads the accounts, preferences and signatures
    /// again, and applies what the file keeps for this iPhone (`app.ios`). An account it
    /// added is signed out until it is signed in to, as any other signed-out account. What
    /// it did (`importedSentence` says it), or nil when it was refused (the alert says why).
    @discardableResult
    func importSettingsBackup(_ pending: PendingBackupImport) async -> BackupReview? {
        guard !isBackingUp else { return nil }
        isBackingUp = true
        defer { isBackingUp = false }
        let bytes = pending.bytes
        guard let done = await engine(report: true, work: { try $0.importSettingsBackup(bytes: bytes) }) else { return nil }
        // A file with Spaces shows its own Space shown (`land`), not the account shown's.
        await reloadAccounts(following: done.spaces == 0)
        // MARK: Spaces: the file's replaced this iPhone's; the Space shown opens as on a switch.
        if done.spaces > 0 {
            spaceChanged()
            await land()
            await spaceMutesChanged()
        }
        await loadPreferences()
        avatarColors.readAgain()
        await applyDevicePreferences(from: bytes)
        let added = Set(done.added.map { $0.lowercased() })
        for account in allAccounts {
            if added.contains(account.email.lowercased()), !account.isOff { signedOut.insert(account.id) }
            await loadSignatures(account.id)
        }
        // The file's per-account switches and Spaces: the badge, the returns and the pushes.
        await notificationPreferencesChanged()
        // The first accounts of this iPhone: the app is there from now on, signed in to or not.
        if phase == .welcome, !accounts.isEmpty { phase = .signedIn }
        if accountID != nil { await showInbox() }
        return done
    }

    /// Applies the backup's `app.ios`, each valid value through the defaults the screens
    /// read, so it shows at once; then notifications follow their sound and buttons. The
    /// per-account switches go to the engine. A file without one (a Mac's, an Android phone's) changes
    /// nothing here.
    func applyDevicePreferences(from bytes: Data) async {
        guard let object = DevicePreferences.object(inBackup: bytes) else { return }
        let current = DevicePreferences(defaults: deviceDefaults)
        let chosen = current.applying(object)
        for (account, on) in DevicePreferences.accountNotifications(inBackup: bytes, accounts: allAccounts) {
            await setNotifies(on, for: account)
        }
        guard chosen != current else { return }
        chosen.save(to: deviceDefaults)
        notifier.setButtons(chosen.notificationButtons)
        await loadNotificationSettings()
        await notificationPreferencesChanged()
    }

    /// What Settings › Backup says after importing, as on the Mac.
    nonisolated static func importedSentence(_ name: String?, _ review: BackupReview) -> String {
        var sentence: String
        let list = listed(review.missing)
        guard let name else {
            sentence = String(localized: "Imported from your computer.")
            if !review.missing.isEmpty { sentence += " " + missingSentence(review.missing) }
            return sentence + signInSentence(review.added)
        }
        if review.missing.isEmpty {
            sentence = String(localized: "Imported from “\(name)”.")
        } else {
            sentence = review.missing.count == 1
                ? String(localized: "Imported from “\(name)”. Add \(list), then import again to bring back its signatures.")
                : String(localized: "Imported from “\(name)”. Add \(list), then import again to bring back their signatures.")
        }
        return sentence + signInSentence(review.added)
    }

    /// Where to sign in to the accounts an import added, after its sentence; empty for none.
    private nonisolated static func signInSentence(_ added: [String]) -> String {
        added.isEmpty ? "" : " " + String(localized: "Sign in to \(listed(added)) in Settings › Accounts.")
    }

    /// The accounts an import could not add, and what to do about it.
    nonisolated static func missingSentence(_ missing: [String]) -> String {
        missing.count == 1
            ? String(localized: "\(listed(missing)) is not on this iPhone: add it, then import again to bring back its signatures.")
            : String(localized: "\(listed(missing)) are not on this iPhone: add them, then import again to bring back their signatures.")
    }

    /// Addresses as a sentence lists them: "a, b and c".
    nonisolated static func listed(_ addresses: [String]) -> String {
        addresses.formatted(.list(type: .and))
    }

    /// The file's bytes, read through its security scope, no more than the engine takes.
    /// A larger file is refused in the engine's words, before it is read whole.
    nonisolated static func readBackupFile(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let bytes: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            bytes = try handle.read(upToCount: backupMaxBytes + 1) ?? Data()
        } catch {
            throw MailError.invalid(String(localized: "It could not be opened: \(error.localizedDescription)"))
        }
        guard bytes.count <= backupMaxBytes else {
            throw MailError.invalid(String(localized: "This file is too large to be a Nimbra settings backup."))
        }
        return bytes
    }
}
