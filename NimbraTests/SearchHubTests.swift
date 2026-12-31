import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What Search has at hand before anything is typed: files, drafts and the mail read last. No network.
@MainActor
struct SearchHubTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)

    @Test func filesComeFromKeptMailNewestFirst() async {
        let (app, _) = await started { state in
            state.kept["old"] = Self.thread("old", at: 100, files: [("Plan.pdf", "application/pdf"), ("signature.asc", "application/pgp-signature"), ("invite.ics", "text/calendar")])
            state.kept["new"] = Self.thread("new", at: 200, files: [("Photo.jpg", "image/jpeg")])
            state.kept["plain"] = Self.thread("plain", at: 300, files: [("Hidden.pdf", "application/pdf")])
        }
        app.listings[Self.inbox] = Listing(threads: [Self.row("old", files: true), Self.row("new", files: true), Self.row("plain", files: false)])
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.files.map(\.attachment.name) == ["Photo.jpg", "Plan.pdf"])
        #expect(app.searchHub.files.map(\.isImage) == [true, false])
        #expect(app.searchHub.files.first?.title == "Photo")
        #expect(app.searchHub.files.filter { $0.matches("ana plan") }.map(\.title) == ["Plan"])
        // Another account's shelves have none of them.
        await app.loadSearchHub(in: ["i1"])
        #expect(app.searchHub.files.isEmpty)
    }

    @Test func aFewThreadsWithFilesNotKeptAreReadAheadAndNotMarkedRead() async {
        let (app, engine) = await started()
        app.listings[Self.inbox] = Listing(threads: (0..<9).map { Self.row("t\($0)", files: true) })
        await app.loadSearchHub(in: ["g1"])
        #expect(engine.calls.filter { $0.hasPrefix("read t") }.count == AppModel.hubReadAhead)
        #expect(!engine.calls.contains { $0.hasPrefix("apply") })
    }

    @Test func offlineAsksNothing() async {
        let (app, engine) = await started()
        app.isOffline = true
        app.listings[Self.inbox] = Listing(threads: [Self.row("t1", files: true)])
        app.noteRead(MailThread.ID(account: "g1", thread: "gone"))
        let before = engine.calls.count
        await app.loadSearchHub(in: ["g1"])
        #expect(!engine.calls.dropFirst(before).contains { $0.hasPrefix("read ") || $0.hasPrefix("summaries") })
        // The row that is not known here waits; the inbox's read mail is there.
        #expect(app.searchHub.read.map(\.id.thread) == ["t1"])
    }

    @Test func peopleAreThoseWrittenToLastMetFirst() async {
        func sent(_ id: String, to address: String, at seconds: Int64) -> NimbraCore.ThreadRow {
            var row = Fixture.row(id, at: seconds)
            row.recipients = [NimbraCore.Person(name: "", address: address)]
            return row
        }
        let (app, engine) = await started { state in
            state.cached[ListingKey(account: "g1", mailbox: .sent)] = [
                sent("s1", to: "ana@example.com", at: 300), sent("s2", to: "Ben@example.com", at: 200),
                sent("s3", to: "unsubscribe@shop.example", at: 400), sent("s4", to: "ana@gmail.com", at: 500),
            ]
        }
        app.isOffline = true
        app.listings[Self.inbox] = Listing(threads: [
            MailThread(row: Fixture.row("1", at: 400, from: "ben@example.com"), account: "g1"),
            MailThread(row: Fixture.row("2", at: 900, from: "deals@shop.example"), account: "g1"),
        ])
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.people.map(\.address) == ["ben@example.com", "ana@example.com"])
        // The name their own mail gives.
        #expect(app.searchHub.people.first?.name == "Ben")
        #expect(!engine.calls.contains { $0.contains("sent") })
    }

    @Test func aFileNamedByAMachineIsCalledAsItsMailAndALogoIsLeftOut() async {
        let (app, _) = await started { state in
            state.kept["t1"] = Self.thread("t1", at: 100, files: [("image001.png", "image/png"), ("logo.png", "image/png")], sizes: ["logo.png": 900])
        }
        app.listings[Self.inbox] = Listing(threads: [Self.row("t1", files: true)])
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.files.map(\.title) == ["Subject t1"])
    }

    @Test func draftsAreThoseTheDeviceKeepsNewestFirst() async {
        let (app, _) = await started { state in
            state.cached[ListingKey(account: "i1", mailbox: .drafts)] = [Fixture.row("d1", at: 100), Fixture.row("d2", at: 200)]
        }
        app.listings[ListingKey(account: "g1", mailbox: .drafts)] = Listing(threads: [MailThread(row: Fixture.row("d3", at: 150), account: "g1")])
        await app.loadSearchHub(in: ["g1", "i1"])
        #expect(app.searchHub.drafts.map(\.id.thread) == ["d2", "d3", "d1"])
    }

    @Test func readMailIsLastFirstOnceEachWithTheRowsNoListHas() async {
        let (app, engine) = await started { state in
            state.remote["g1"] = ["far": Fixture.row("far")]
        }
        app.listings[Self.inbox] = Listing(threads: [Self.row("near", files: false)])
        for id in ["near", "gone", "far", "near"] { app.noteRead(MailThread.ID(account: "g1", thread: id)) }
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.read.map(\.id.thread) == ["near", "far"])
        #expect(engine.calls.contains { $0.hasPrefix("summaries g1") && $0.contains("far") && !$0.contains("near") })
        await app.loadSearchHub(in: ["i1"])
        #expect(app.searchHub.read.isEmpty)
    }

    @Test func readMailGoesOnWithWhatWasReadInTheInboxAndDone() async {
        let (app, _) = await started { state in
            state.cached[ListingKey(account: "g1", mailbox: .done)] = [Fixture.row("done", at: 300), Fixture.row("near", at: 100)]
        }
        app.isOffline = true
        app.listings[Self.inbox] = Listing(threads: [
            Self.row("near", files: false), MailThread(row: Fixture.row("unread", unread: true, at: 400), account: "g1"),
            MailThread(row: Fixture.row("old", at: 200), account: "g1"),
        ])
        app.noteRead(MailThread.ID(account: "g1", thread: "near"))
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.read.map(\.id.thread) == ["near", "done", "old"])
    }

    @Test func readMailKeepsIdsOnlyAndGoesWithTheMail() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/read.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let (app, _) = await started()
        app.readMailStore = KeptList(file: file)
        app.listings[Self.inbox] = Listing(threads: [Self.row("t1", files: false)])
        app.noteRead(MailThread.ID(account: "g1", thread: "t1"))
        app.noteRead(MailThread.ID(account: "i1", thread: "t2"))
        let written = try #require(String(data: Data(contentsOf: file), encoding: .utf8))
        #expect(written.contains("t1"))
        #expect(!written.contains("Subject"))

        await app.removeAccount("i1")
        #expect(app.readMail.map(\.account) == ["g1"])
        await app.clearKeptMail()
        #expect(app.readMail.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func readMailHasAnEnd() async {
        let (app, _) = await started()
        for index in 0..<(AppModel.readMailKept + 5) { app.noteRead(MailThread.ID(account: "g1", thread: "t\(index)")) }
        #expect(app.readMail.count == AppModel.readMailKept)
        #expect(app.readMail.first?.thread == "t\(AppModel.readMailKept + 4)")
    }

    // MARK: Privacy

    @Test func gatekeepersMailIsNeitherNotedNorShown() async {
        let (app, _) = await started()
        app.isOffline = true
        app.waitingMail = [Self.row("wait", files: true)]
        app.noteRead(MailThread.ID(account: "g1", thread: "wait"))
        #expect(app.readMail.isEmpty)
        app.listings[Self.inbox] = Listing(threads: [Self.row("wait", files: true)])
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.read.isEmpty)
        #expect(app.searchHub.files.isEmpty)
    }

    @Test func anEncryptedSubjectStaysWhereItIsOpen() async {
        let (app, _) = await started { $0.cached[ListingKey(account: "g1", mailbox: .done)] = [] }
        app.isOffline = true
        app.listings[Self.inbox] = Listing(threads: [Self.row("t1", files: false)])
        var open = Self.row("t1", files: false)
        open.subject = "The secret plan"
        app.opened[open.id] = open
        app.noteRead(open.id)
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.read.map(\.thread.subject) == ["Subject t1"])
    }

    @Test func aSearchForAnEncryptedSubjectIsNotKept() async {
        let (app, _) = await started()
        var open = Self.row("t1", files: false)
        open.subject = "The secret plan"
        open.messages = [Nimbra.Message(SecurityFixture.message("<1>", protectedSubject: "The secret plan"))]
        app.opened[open.id] = open
        app.findRelated(.subject, of: open.id)
        #expect(app.searchRequest?.isKept == false)
        app.findRelated(.from, of: open.id)
        #expect(app.searchRequest?.isKept == true)
    }

    @Test func mailTrashedLeavesTheMailReadLast() async {
        let (app, _) = await started { $0.remote["g1"] = ["far": Fixture.row("far")] }
        let id = MailThread.ID(account: "g1", thread: "far")
        app.noteRead(id)
        await app.loadSearchHub(in: ["g1"])
        #expect(app.searchHub.read.map(\.id) == [id])
        app.remove(id)
        #expect(app.readRows[id] == nil)
    }

    @Test func anothersShelvesNeverShow() async {
        let (app, _) = await started()
        app.isOffline = true
        app.listings[Self.inbox] = Listing(threads: [Self.row("t1", files: false)])
        await app.loadSearchHub(in: ["g1"])
        app.pickSearchAccount("g1")
        #expect(!app.shownHub.isEmpty)
        app.pickSearchAccount("i1")
        #expect(app.shownHub.isEmpty)
    }

    @Test func clearingOneAccountTakesItsRowsOutOfTheMergedLists() async {
        let (app, _) = await started()
        app.isOffline = true
        let all = ListingKey.every(.inbox)
        app.listings[all] = Listing(threads: [
            Self.row("t1", files: false), MailThread(row: Fixture.row("t2"), account: "i1"),
        ])
        app.showsEveryAccount = false
        await app.clearAccountMail("g1")
        #expect(app.listings[all]?.threads.map(\.id.account) == ["i1"])
    }

    @Test func readMailNoListHasOpensFromItsRow() async {
        let (app, _) = await started { $0.cached[ListingKey(account: "g1", mailbox: .done)] = [Fixture.row("done")] }
        app.isOffline = true
        await app.loadSearchHub(in: ["g1"])
        let id = MailThread.ID(account: "g1", thread: "done")
        #expect(app.thread(id) == nil)
        app.prepareToOpen(id)
        #expect(app.thread(id)?.subject == "Subject done")
    }

    // MARK: Fixtures

    private static func row(_ id: String, files: Bool) -> Nimbra.MailThread {
        var thread = MailThread(row: Fixture.row(id), account: "g1")
        thread.hasAttachments = files
        return thread
    }

    /// `files`: names, each with its type.
    private static func thread(_ id: String, at seconds: Int64, files: [(name: String, mime: String)], sizes: [String: UInt64] = [:]) -> NimbraCore.MailThread {
        let message = MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: "<\(id)@example.com>",
            timestampMs: seconds * 1000, snippet: "Hi", blocks: [], text: "Hi", html: nil,
            attachments: files.map { AttachmentInfo(messageId: id, attachmentId: $0.name, name: $0.name, mime: $0.mime, size: sizes[$0.name] ?? 90_000) },
            unsubscribe: nil, authenticity: .unknown, ownCopy: false
        )
        return NimbraCore.MailThread(id: id, messages: [message])
    }

    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { setUp(&$0) }
        let app = Fixture.app(engine)
        await app.start()
        return (app, engine)
    }
}
