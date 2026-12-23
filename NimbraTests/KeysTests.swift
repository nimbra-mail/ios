import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Seals, the accounts' keys and certificates, people's keys, and what of encrypted mail
/// leaves the engine: notifications and files. No network, Keychain or real key.
@MainActor
struct KeysTests {
    private let thread = Nimbra.MailThread.ID(account: "g1", thread: "t1")

    // MARK: Seals

    @Test func eachVerdictHasItsSeal() {
        let security = { SecurityFixture.security($0, $1) }
        #expect(security(.trusted, .none).seals == [.signed])
        #expect(security(.trusted, .decrypted).seals == [.signedAndEncrypted])
        #expect(security(.untrusted, .none).seals == [.keyNotVerified])
        #expect(SecurityFixture.security(.untrusted, scheme: .smime).seals == [.notVerified])
        #expect(security(.untrusted, .decrypted).seals == [.keyNotVerified, .encrypted])
        #expect(security(.mismatch, .none).seals == [.signerMismatch])
        #expect(security(.invalid, .decrypted).seals == [.invalid, .encrypted])
        #expect(security(nil, .decrypted).seals == [.encrypted])
        #expect(security(nil, .locked).seals == [.locked])
        #expect(security(nil, .none).seals.isEmpty)
    }

    @Test func onlyATrustedSignatureLooksAndReadsLikeOne() {
        let trusted: Set<Seal> = [.signed, .signedAndEncrypted]
        #expect(Set(Seal.allCases.filter { $0.tone == .verified }) == trusted)
        for verdict in [SignatureVerdict.trusted, .untrusted, .mismatch, .invalid] {
            for encryption in [EncryptionState.none, .decrypted, .locked] {
                for scheme in [SecurityScheme.openPgp, .smime] {
                    for changed in [false, true] {
                        for signer in [SecurityFixture.certificate, nil] {
                            let security = SecurityFixture.security(verdict, encryption, scheme: scheme, changed: changed, signer: signer)
                            let reads = !trusted.isDisjoint(with: security.seals)
                            let should = verdict == .trusted && !changed && signer != nil && encryption != .locked
                            #expect(reads == should)
                        }
                    }
                }
            }
        }
        // VoiceOver reads the words: no two seals share them.
        #expect(Set(Seal.allCases.map(\.title)).count == Seal.allCases.count)
    }

    // MARK: Importing

    @Test func importErrorsSayWhatToDo() async {
        let (app, engine) = await started()
        for problem in [KeyImportProblem.unreadable, .wrongPassphrase] {
            engine.fail("importKey", with: .KeyImport(problem: problem))
            let key = await app.importKey("g1", bytes: Data([1]), passphrase: "secret")
            #expect(key == .refused(MailError.keyImportMessage(problem, .openPgp)))
            engine.fail("importCertificate", with: .KeyImport(problem: problem))
            let certificate = await app.importCertificate("g1", p12: SecurityFixture.p12, password: "secret")
            #expect(certificate == .refused(MailError.keyImportMessage(problem, .smime)))
        }
        #expect(MailError.keyImportMessage(.unreadable, .smime) != MailError.keyImportMessage(.wrongPassphrase, .smime))
    }

    @Test func aFileThatIsNoCertificateIsNotAWrongPassword() async {
        let (app, engine) = await started()
        for bytes in [Data(), Data("hello, this is a text file".utf8), Data("-----BEGIN CERTIFICATE-----".utf8), SecurityFixture.p12.dropLast()] {
            #expect(!KeyFile.isPKCS12(Data(bytes)))
            let result = await app.importCertificate("g1", p12: Data(bytes), password: "secret")
            #expect(result == .refused(MailError.keyImportMessage(.unreadable, .smime)))
        }
        #expect(!engine.calls.contains { $0.hasPrefix("importCertificate") })
        #expect(KeyFile.isPKCS12(SecurityFixture.p12))
        // With a long length, as real ones have, and with none stated.
        #expect(KeyFile.isPKCS12(Data([0x30, 0x82, 0x01, 0x04, 0x02, 0x01, 0x03, 0x30]) + Data(count: 256)))
        #expect(KeyFile.isPKCS12(Data([0x30, 0x80, 0x02, 0x01, 0x03, 0x30, 0x80, 0x00])))
        // Data that does not start at zero is read from its own start.
        #expect(KeyFile.isPKCS12((Data([9, 9]) + SecurityFixture.p12).dropFirst(2)))
    }

    @Test func aLockedKeyAsksForItsPassphraseOnceAndKeepsItNowhere() async {
        let (app, engine) = await started()
        engine.fail("importKey", with: .KeyImport(problem: .needsPassphrase))
        #expect(await app.importKey("g1", bytes: Data([1]), passphrase: "") == .needsPassphrase)
        #expect(await app.importKey("g1", bytes: Data([1]), passphrase: "hunter2") == .added)
        // None typed is none, not an empty one.
        #expect(engine.calls.filter { $0.hasPrefix("importKey") } == ["importKey g1 locked", "importKey g1 unlocked"])
        var state = ""
        dump(app.accountKeys, to: &state)
        #expect(!state.contains("hunter2"))
    }

    @Test func aKeyFileIsNeverPrinted() {
        let file = KeyFile(name: "OpenPGP_secret.asc", bytes: Data("hunter2".utf8))
        var dumped = ""
        dump(file, to: &dumped)
        for text in ["\(file)", String(reflecting: file), dumped] {
            #expect(!text.contains("hunter2") && !text.contains("secret") && !text.contains("bytes"))
        }
    }

    @Test func aPickedFileIsReadUpToTheLimitAndItsCopyDeleted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "key.asc")
        try Data(count: KeyFile.limit).write(to: copy)
        #expect(KeyFile.read(copy)?.bytes.count == KeyFile.limit)
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        // One too large is not taken, and its copy goes too.
        try Data(count: KeyFile.limit + 1).write(to: copy)
        #expect(KeyFile.read(copy) == nil)
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        // The person's own file is never touched.
        let own = folder.appending(path: "own.asc")
        try Data([1]).write(to: own)
        let elsewhere = folder.appending(path: "elsewhere", directoryHint: .isDirectory)
        KeyFile.removeCopy(own, home: elsewhere, temporary: elsewhere)
        #expect(FileManager.default.fileExists(atPath: own.path(percentEncoded: false)))
    }

    @Test func onlyAKeyIsTakenFromTheClipboard() {
        #expect(KeyFile.armored("x\n-----BEGIN PGP PRIVATE KEY BLOCK-----\n…") != nil)
        #expect(KeyFile.armored("hunter2") == nil)
        #expect(KeyFile.armored("-----BEGIN PGP PUBLIC KEY BLOCK-----" + String(repeating: "x", count: KeyFile.limit)) == nil)
    }

    // MARK: The account's

    @Test func makingAKeyNeverReplacesOne() async {
        let (app, engine) = await started()
        #expect(await app.makeKey("g1"))
        #expect(await app.makeKey("g1"))
        #expect(engine.calls.filter { $0.hasPrefix("generateKey") }.count == 1)
    }

    @Test func aRefusedKeychainIsSaidNotShownAsNoKey() async {
        let (app, engine) = await started()
        engine.fail("accountSecurity", with: .Keychain(message: "locked"), times: 50)
        #expect(await app.loadKeys("g1") == nil)
        #expect(app.accountKeys["g1"] == nil)
        #expect(app.keysRefused["g1"] != nil)
        engine.state.withLock { $0.failures = [:] }
        #expect(await app.loadKeys("g1") != nil)
        #expect(app.keysRefused["g1"] == nil)
    }

    @Test func theDefaultsAndTheStandardAreKept() async {
        let (app, engine) = await started()
        engine.state.withLock {
            $0.securities["g1"] = AccountSecurity(
                hasOpenpgpKey: true, hasSmimeCertificate: true, scheme: .openPgp,
                protection: MessageProtection(sign: false, encrypt: false, scheme: .openPgp)
            )
        }
        await app.loadKeys("g1")
        await app.setDefaultProtection(sign: true, encrypt: false, for: "g1")
        await app.chooseScheme(.smime, for: "g1")
        #expect(app.accountKeys["g1"]?.security.scheme == .smime)
        #expect(app.accountKeys["g1"]?.security.protection.sign == true)
        // One that is refused goes back.
        engine.fail("setDefaultProtection", with: .Failed(message: "no"))
        await app.setDefaultProtection(sign: false, encrypt: true, for: "g1")
        #expect(app.accountKeys["g1"]?.security.protection == MessageProtection(sign: true, encrypt: false, scheme: .smime))
        #expect(app.alert != nil)
    }

    @Test func aBackupIsLockedWithWhatWasTyped() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.ownKeys["g1"] = SecurityFixture.key("0123456789ABCDEF0123456789ABCDEF") }
        let backup = await app.keyFile("g1", backup: true, passphrase: "hunter2")
        #expect(backup == KeyFile(name: "OpenPGP_0x0123456789ABCDEF_secret.asc", bytes: Data("secret g1".utf8)))
        _ = await app.keyFile("g1", backup: true)
        #expect(engine.calls.filter { $0.hasPrefix("backup") } == ["backup g1 locked", "backup g1 open"])
        let shared = await app.keyFile("g1", backup: false)
        #expect(shared == KeyFile(name: "OpenPGP_0x0123456789ABCDEF.asc", bytes: Data("public g1".utf8)))
    }

    @Test func turningAnAccountOffForgetsItsKeysHere() async {
        // Another account stays on: the last one cannot be turned off.
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.ownKeys["g1"] = SecurityFixture.key("own") }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadKeys("g1")
        #expect(app.accountKeys["g1"]?.openpgp != nil)
        #expect(await app.turnAccountOff("g1"))
        #expect(app.accountKeys["g1"] == nil)
    }

    // MARK: People's

    @Test func theKeyBookLeavesOutTheAccountsOwn() async {
        let (app, engine) = await started()
        engine.state.withLock {
            $0.ownKeys["g1"] = SecurityFixture.key("own")
            $0.book = [SecurityFixture.known("own", .verified), SecurityFixture.known("ben", .unverified)]
        }
        await app.loadKeyBook()
        #expect(app.keyBook?.map(\.key.fingerprint) == ["ben"])
        #expect(await app.bookKey("own")?.isOwn == true)
        #expect(await app.bookKey("ben")?.isOwn == false)
        #expect(await app.bookKey("none") == nil)
    }

    @Test func aChangedKeyShowsTheOneBeforeAndIsAcceptedOrRemoved() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.book = [SecurityFixture.known("old", .verified), SecurityFixture.known("new", .changed)] }
        #expect(await app.bookKey("new")?.before?.key.fingerprint == "old")
        #expect(await app.bookKey("old")?.before == nil)
        #expect(await app.verifyKey("new"))
        #expect(await app.bookKey("new")?.known.trust == .verified)
        #expect(await app.removeBookKey("new"))
        #expect(app.keyBook?.map(\.key.fingerprint) == ["old"])
    }

    @Test func fingerprintsReadInGroups() {
        #expect(OpenPgpKey.groups("0123456789ABCDEF01") == ["0123", "4567", "89AB", "CDEF", "01"])
        #expect(OpenPgpKey.groups("0123 4567") == ["0123", "4567"])
        #expect(OpenPgpKey.groups("AA:BB:CC") == ["AA:BB:CC"])
        #expect(SecurityFixture.key("0123456789ABCDEF").shortFingerprint == "0123 … CDEF")
    }

    // MARK: What leaves the engine: notifications

    @Test func aNotificationKeepsBackWhatWasDecrypted() {
        var row = Fixture.row("t1")
        row.subject = "Offer"
        row.snippet = "The number is 9"
        let note = MailNotification.thread(row, account: "g1", sound: true)
        for reading in [MailNotification.Reading.sealed, .unknown] {
            let shown = note.withholding(reading)
            #expect(shown.title == "Ben")
            #expect(shown.subtitle.isEmpty)
            #expect(!shown.body.contains("number") && !shown.body.contains("Offer"))
        }
        #expect(note.withholding(.sealed).body == "Encrypted message")
        #expect(note.withholding(.unknown).body == "New message")
        #expect(note.withholding(.clear) == note)
    }

    @Test func newMailKeptHereEncryptedShowsNeitherSubjectNorWords() async {
        let (app, engine) = await started()
        let notifier = await allowed(app)
        engine.state.withLock { state in
            state.changes["g1"] = news(["sealed", "clear", "new"])
            state.kept["sealed"] = Self.sealed("sealed")
            state.kept["clear"] = Self.clear("clear")
        }
        await app.checkForNewMail(canAsk: false)
        let shown = Dictionary(uniqueKeysWithValues: notifier.shown.map { ($0.thread ?? "", $0) })
        #expect(shown["sealed"]?.subtitle == "")
        #expect(shown["sealed"]?.body == "Encrypted message")
        #expect(shown["clear"]?.subtitle == "Subject clear")
        // Not kept here: its row is the server's, which never saw the decrypted one.
        #expect(shown["new"]?.subtitle == "Subject new")
    }

    @Test func newMailThatCannotBeCheckedIsWithheld() async {
        let (app, engine) = await started()
        let notifier = await allowed(app)
        engine.state.withLock { $0.changes["g1"] = news(["a"]) }
        engine.fail("cachedThread", with: .Failed(message: "no"), times: 50)
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.first?.subtitle == "")
        #expect(notifier.shown.first?.body == "New message")
    }

    @Test func aSnoozesReturnShowsItsSubjectOnlyWhenItCameInTheClear() async {
        let (app, engine) = await started()
        let notifier = await allowed(app)
        let soon = Date.now.milliseconds + 3_600_000
        engine.state.withLock { state in
            state.snoozed["g1"] = ["sealed", "clear", "gone"].map { Fixture.snoozed($0, at: soon) }
            state.kept["sealed"] = Self.sealed("sealed")
            state.kept["clear"] = Self.clear("clear")
        }
        await app.scheduleSnoozeReturns()
        let bodies = Dictionary(uniqueKeysWithValues: notifier.pending.values.map { ($0.thread ?? "", $0.body) })
        #expect(bodies["sealed"] == "Encrypted message")
        #expect(bodies["clear"] == "Subject clear")
        // No longer kept: the subject the store has may be a decrypted one.
        #expect(bodies["gone"] == "Ben")
    }

    @Test func aReturnThatShowsNowIsWithheldToo() async {
        let (app, engine) = await started()
        let notifier = await allowed(app)
        let past = Date.now.milliseconds - 1_000
        engine.state.withLock { state in
            state.snoozed["g1"] = [Fixture.snoozed("sealed", at: past)]
            state.due["g1"] = [Fixture.snoozed("sealed", at: past)]
            state.kept["sealed"] = Self.sealed("sealed")
        }
        await app.wakeDueSnoozes()
        #expect(notifier.shown.map(\.body) == ["Encrypted message"])
    }

    // MARK: What leaves the engine: files

    @Test func anEncryptedMessagesFileIsKnownAsOne() throws {
        let file = AttachmentInfo(messageId: "m1", attachmentId: "a1", name: "Plan.pdf", mime: "application/pdf", size: 4)
        for encryption in [EncryptionState.decrypted, .locked] {
            let sealed = Nimbra.Message(SecurityFixture.message(security: SecurityFixture.security(nil, encryption), attachments: [file]))
            #expect(sealed.isSealed)
            #expect(sealed.attachments.map(\.isSealed) == [true])
        }
        let signed = Nimbra.Message(SecurityFixture.message(security: SecurityFixture.security(.trusted), attachments: [file]))
        #expect(!signed.isSealed)
        #expect(signed.attachments.map(\.isSealed) == [false])
    }

    @Test func aSharedFileIsReadWithoutTouchingTheDisk() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.files["a1"] = Data("%PDF".utf8) }
        let attachment = Attachment(name: "Plan.pdf", kind: "PDF", size: .init(value: 4, unit: .bytes), messageID: "m1", attachmentID: "a1")
        let id = Nimbra.MailThread.ID(account: "g1", thread: UUID().uuidString)
        #expect(await app.attachmentData(attachment, in: id) == Data("%PDF".utf8))
        #expect(!FileManager.default.fileExists(atPath: AttachmentFiles.folder(for: id).path(percentEncoded: false)))
    }

    @Test func aPreviewedFileGoesWhenThePreviewCloses() throws {
        let id = Nimbra.MailThread.ID(account: "g1", thread: UUID().uuidString)
        let first = try AttachmentFiles.write(Data([1]), named: "a.pdf", for: id)
        let second = try AttachmentFiles.write(Data([2]), named: "a.pdf", for: id)
        defer { AttachmentFiles.remove(for: id) }
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
        AttachmentFiles.remove(first)
        #expect(!exists(first.deletingLastPathComponent()))
        #expect(exists(second))
        // Only its own files: neither their folders nor anything elsewhere.
        AttachmentFiles.remove(AttachmentFiles.folder(for: id))
        AttachmentFiles.remove(AttachmentFiles.root.appending(path: "../x/y/z.pdf"))
        #expect(exists(second))
        #expect(try AttachmentFiles.root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func aLockedMessageShowsNothingOfItsOwn() async {
        let (app, _) = await started()
        let locked = Nimbra.Message(SecurityFixture.message(security: SecurityFixture.security(nil, .locked)))
        #expect(locked.isLocked)
        #expect(!app.showsOriginal(locked))
    }

    @Test func theProtectedSubjectIsTheOneShown() {
        let messages = [
            Nimbra.Message(SecurityFixture.message("<1>", protectedSubject: "Offer")), Nimbra.Message(SecurityFixture.message("<2>")),
        ]
        #expect(Nimbra.MailThread.protectedSubject(messages, listed: "...") == "Offer")
        #expect(Nimbra.MailThread.protectedSubject([messages[1]], listed: "Plans") == "Plans")
    }

    // MARK: Fixtures

    private static func sealed(_ id: String) -> NimbraCore.MailThread {
        NimbraCore.MailThread(id: id, messages: [SecurityFixture.message(security: SecurityFixture.security(nil, .decrypted), protectedSubject: "Offer")])
    }

    private static func clear(_ id: String) -> NimbraCore.MailThread {
        NimbraCore.MailThread(id: id, messages: [SecurityFixture.message()])
    }

    private func news(_ ids: [String]) -> SyncResult {
        SyncResult(
            cursor: "c2", changedThreads: ids, newUnreadInbox: ids, named: ids.map { Fixture.row($0, unread: true) },
            moreNew: 0, notify: true, expired: false
        )
    }

    private func allowed(_ app: AppModel) async -> FakeNotifier {
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.loadNotificationSettings()
        return notifier
    }

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        return (app, engine)
    }
}
