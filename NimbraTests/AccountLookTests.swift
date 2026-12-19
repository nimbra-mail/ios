import Foundation
import NimbraCore
import SwiftUI
import Testing
@testable import Nimbra

/// An account's nickname and colour, label colours, storage per account and the settings
/// backup, on the fake engine.
@MainActor
struct AccountLookTests {
    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    private static let backupName = NimbraCore.settingsBackupFileName()

    // MARK: Nickname and colour

    @Test func aNicknameNamesTheAccountInPlaceOfItsDomain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        #expect(app.accounts.first?.name == "gmail.com")

        await app.setAccountNickname("g1", "  Work \n")
        #expect(engine.calls.contains("nickname g1 Work"))
        #expect(app.accounts.first?.nickname == "Work")
        #expect(app.accounts.first?.name == "Work")

        // Empty shows the domain again.
        await app.setAccountNickname("g1", "")
        #expect(app.accounts.first?.name == "gmail.com")
    }

    @Test func aRefusedNicknameIsPutBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        engine.fail("setAccountNickname", with: .Invalid(message: "Too long."))
        await app.setAccountNickname("g1", "Work")
        #expect(app.accounts.first?.nickname == "")
        #expect(app.alert == .invalid("Too long."))
    }

    @Test func theColourIsKeptAndTintsTheAccount() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        #expect(app.accounts.first?.tint == nil)

        await app.setAccountColor("g1", "#16A766")
        #expect(engine.calls.contains("color g1 #16A766"))
        // As the engine keeps it: lower case.
        #expect(app.accounts.first?.color == "#16a766")
        #expect(app.accounts.first?.tint != nil)

        await app.setAccountColor("g1", nil)
        #expect(app.accounts.first?.color == nil)
        #expect(app.accounts.first?.tint == nil)
    }

    @Test func aRefusedColourIsPutBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        engine.fail("setAccountColor", with: .Invalid(message: "No."))
        await app.setAccountColor("g1", "#4a86e8")
        #expect(app.accounts.first?.color == nil)
    }

    @Test func thePaletteIsTheEnginesInTheMacsOrder() {
        let palette = AppModel.palette
        #expect(palette.first?.name == "Red")
        #expect(palette.count == 10)
        #expect(palette.allSatisfy { Color(engineHex: $0.hex) != nil })
    }

    @Test func onlyAnEngineHexIsAColour() {
        #expect(Color(engineHex: "#4a86e8") != nil)
        #expect(Color(engineHex: "#4A86E8") != nil)
        #expect(Color(engineHex: nil) == nil)
        #expect(Color(engineHex: "") == nil)
        #expect(Color(engineHex: "4a86e8") == nil)
        #expect(Color(engineHex: "#4a86e") == nil)
        #expect(Color(engineHex: "#+a86e8") == nil)
        #expect(Color(engineHex: "#zzzzzz") == nil)
    }

    // MARK: Label colours

    @Test func aLabelsColourShowsAtOnceAndStays() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let travel = try #require(app.labels("g1").first)
        #expect(travel.color == nil)

        let kept = await app.setLabelColor(travel, "#fb4c2f", in: "g1")
        #expect(kept)
        #expect(engine.calls.contains("setLabelColor L1 #fb4c2f"))
        #expect(app.labels("g1").first?.color == "#fb4c2f")
        #expect(app.labelColor(named: "Travel", in: "g1") == "#fb4c2f")
        #expect(LabelTree.nodes(app.labels("g1")).first?.label.color == "#fb4c2f")

        await app.setLabelColor(try #require(app.labels("g1").first), nil, in: "g1")
        #expect(app.labels("g1").first?.color == nil)
    }

    @Test func aLabelInsideAnotherSharesItsColourUnlessItHasOne() {
        let labels = [
            MailLabel(id: "1", name: "Finance", index: 0, color: "#16a766"),
            MailLabel(id: "2", name: "Finance/Taxes", index: 1),
            MailLabel(id: "3", name: "Finance/Bills", index: 2, color: "#fb4c2f"),
        ]
        let nodes = LabelTree.nodes(labels)
        #expect(nodes.map(\.topColor) == ["#16a766", "#16a766", "#16a766"])
        #expect(nodes.first { $0.label.name == "Finance/Bills" }?.label.color == "#fb4c2f")
    }

    @Test func aRefusedLabelColourIsPutBack() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let travel = try #require(app.labels("g1").first)
        engine.fail("setLabelColor", with: .Offline)
        let kept = await app.setLabelColor(travel, "#fb4c2f", in: "g1")
        #expect(!kept)
        #expect(app.labels("g1").first?.color == nil)
    }

    // MARK: Storage

    @Test func storageIsReadAndAnAccountsMailCleared() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.storage = ["g1": 48_300_000, "i1": 1_200_000] }
        let app = await app(engine)
        await app.loadStorage()
        #expect(app.accountStorage == ["g1": 48_300_000, "i1": 1_200_000])

        let cleared = await app.clearAccountMail("g1")
        #expect(cleared)
        #expect(engine.calls.contains("clearAccountMail g1"))
        #expect(app.accountStorage["g1"] == 0)
        // The other account keeps its own.
        #expect(app.accountStorage["i1"] == 1_200_000)
    }

    @Test func aSignedOutAccountIsNotCleared() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.storage = ["g1": 10] }
        let app = await app(engine)
        await app.loadStorage()
        engine.fail("clearAccountMail", with: .SignedOut(accountId: "g1"))
        let cleared = await app.clearAccountMail("g1")
        #expect(!cleared)
        #expect(app.accountStorage["g1"] == 10)
        #expect(app.signedOut.contains("g1"))
    }

    // MARK: Backup

    @Test func exportsTheEnginesBackupUnderItsName() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let backup = await app.makeSettingsBackup()
        // The engine's file, with this iPhone's own settings beside it (`DevicePreferencesTests`).
        let file = try? JSONSerialization.jsonObject(with: backup?.bytes ?? Data()) as? [String: Any]
        #expect(file?["nimbra"] as? String == "settings")
        #expect((file?["app"] as? [String: Any])?[DevicePreferences.appKey] is [String: Any])
        #expect(backup?.name == Self.backupName)
        #expect(!app.isBackingUp)
    }

    @Test func aBackupIsReviewedThenImported() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let review = BackupReview(accounts: ["ana@gmail.com"], added: ["ben@gmail.com"], missing: ["old@example.org"])
        engine.state.withLock { $0.backupReview = review }
        let app = await app(engine)
        let file = try writeFile(Data(#"{"nimbra":"settings","format":1}"#.utf8))

        let pending = try #require(await app.reviewSettingsBackup(at: file))
        #expect(pending.review == review)
        #expect(pending.name == file.lastPathComponent)
        // Reviewing changes nothing.
        #expect(!engine.calls.contains("importSettingsBackup"))
        #expect(app.accounts.count == 1)

        let done = await app.importSettingsBackup(pending)
        #expect(done == review)
        #expect(engine.state.withLock { $0.backupRead } == pending.bytes)
        // The account it added is there, signed out, for its usual sign-in.
        let added = try #require(app.accounts.first { $0.email == "ben@gmail.com" })
        #expect(app.signedOut.contains(added.id))
        #expect(!app.signedOut.contains("g1"))
    }

    @Test func aFileThatIsNotABackupIsRefusedInTheEnginesWords() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let file = try writeFile(Data("not json".utf8))
        let pending = await app.reviewSettingsBackup(at: file)
        #expect(pending == nil)
        #expect(app.alert == .invalid("This file is not a Nimbra settings backup."))
    }

    @Test func aFileTooLargeIsNeverReadWhole() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.backupReview = BackupReview(accounts: [], added: [], missing: []) }
        let app = await app(engine)
        let file = try writeFile(Data(count: AppModel.backupMaxBytes + 1))
        let pending = await app.reviewSettingsBackup(at: file)
        #expect(pending == nil)
        // The engine was never handed it.
        #expect(!engine.calls.contains("reviewSettingsBackup"))
        #expect(app.alert == .invalid(String(localized: "This file is too large to be a Nimbra settings backup.")))
    }

    @Test func aFileThatIsGoneSaysItCouldNotBeOpened() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let gone = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID().uuidString).json")
        #expect(await app.reviewSettingsBackup(at: gone) == nil)
        guard case .invalid(let message) = app.alert else {
            Issue.record("expected an alert")
            return
        }
        #expect(message.hasPrefix("It could not be opened:"))
    }

    @Test func theSentenceAfterImportingSaysWhatIsLeft() {
        let name = "Nimbra Settings.json"
        #expect(AppModel.importedSentence(name, BackupReview(accounts: ["a@x.com"], added: [], missing: [])) == "Imported from “\(name)”.")
        #expect(
            AppModel.importedSentence(name, BackupReview(accounts: [], added: ["b@x.com", "c@x.com"], missing: ["d@x.com"]))
                == "Imported from “\(name)”. Add d@x.com, then import again to bring back its signatures. Sign in to b@x.com and c@x.com in Settings › Accounts."
        )
        #expect(AppModel.listed(["a", "b", "c"]) == "a, b, and c" || AppModel.listed(["a", "b", "c"]) == "a, b and c")
    }

    // MARK: Errors

    @Test func aCertificateForAnotherNameKeepsTheNameToOffer() {
        let error = MailError(NimbraError.CertificateName(incoming: true, host: "mail.example.org", names: ["*.host.net"], suggested: "imap.host.net"))
        #expect(error == .certificateName(incoming: true, host: "mail.example.org", names: ["*.host.net"], suggested: "imap.host.net"))
        #expect(error.message.contains("imap.host.net"))
    }

    private func writeFile(_ bytes: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).json")
        try bytes.write(to: url)
        return url
    }
}
