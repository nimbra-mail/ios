import Foundation
import NimbraCore

/// A closed message that could not be saved to Drafts, as it is kept on this iPhone until it
/// is: everything needed to go on writing it, or to save it as it asks.
nonisolated struct HeldDraft: Codable, Sendable {
    struct Signature: Codable, Sendable {
        var id: String?
        var html: String
        var saved: String?
    }

    struct File: Codable, Sendable {
        var name: String
        var mime: String
        var bytes: Data
        var isOwnKey: Bool
    }

    struct Kept: Codable, Sendable {
        var messageId: String
        var attachmentId: String
        var name: String
        var mime: String
        var size: UInt64
    }

    struct Reply: Codable, Sendable {
        var threadId: String
        var messageId: String
        var references: [String]
        var homeAccount: String?
        var homeThread: String?
    }

    struct Protection: Codable, Sendable {
        var sign: Bool
        var encrypt: Bool
        var isSmime: Bool
    }

    /// Names its file. Kept while it is held, however often it is written again.
    var id: UUID
    var kind: String
    var account: Account.ID
    var alias: String?
    var to: [String]
    var cc: [String]
    var bcc: [String]
    var alwaysBcc: [String]
    var typingTo: String
    var typingCc: String
    var typingBcc: String
    var subject: String
    var written: String
    var text: String
    var signature: Signature?
    var signatureText: String
    var quoted: String?
    var quoteHtml: String?
    var files: [File]
    var kept: [Kept]
    var reply: Reply?
    var draftID: String?
    /// When its draft goes by itself, while it is scheduled (`Composer.scheduledFor`).
    var scheduledFor: Date?
    /// It has that time but is off the list (`Composer.Schedule.off`).
    var isOffSchedule: Bool?
    var scheduledTo: [String]?
    var protection: Protection?
    /// Its account's defaults were read, so `protection` is all it asks for. False: they are
    /// still to be added before anything is saved (`AppModel.ensureProtection`).
    var hasDefaults: Bool
    var wantsKey: Bool?
}

/// Where they are kept: a file each, readable by this app only (0700 and 0600), encrypted while
/// the iPhone is locked (complete file protection), out of every backup, and removed as soon
/// as the message is saved, sent or discarded, or its account is removed.
nonisolated struct HeldDraftStore: Sendable {
    /// Nil keeps nothing (the sample mail, previews).
    var folder: URL?

    static let app = HeldDraftStore(folder: URL.applicationSupportDirectory.appending(path: "HeldDrafts", directoryHint: .isDirectory))
    static let nowhere = HeldDraftStore(folder: nil)

    /// Writes one, over what was kept of it. Whether it is kept. Disk.
    func keep(_ draft: HeldDraft) -> Bool {
        guard let file = file(draft.id), let data = try? JSONEncoder().encode(draft) else { return false }
        do {
            try prepare()
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
            return true
        } catch {
            return false
        }
    }

    /// All of them, and whether every one could be read: while the iPhone is locked none can.
    /// One that cannot be read stays where it is. Disk.
    func load() -> (drafts: [HeldDraft], isWhole: Bool) {
        guard let folder, FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return ([], true) }
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return ([], false) }
        let named = files.filter { $0.pathExtension == Self.kind }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let drafts = named.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(HeldDraft.self, from: $0) }
        }
        return (drafts, drafts.count == named.count)
    }

    func remove(_ id: UUID) {
        if let file = file(id) { try? FileManager.default.removeItem(at: file) }
    }

    private static let kind = "draft"

    private func file(_ id: UUID) -> URL? {
        folder?.appending(path: "\(id.uuidString).\(Self.kind)", directoryHint: .notDirectory)
    }

    private func prepare() throws {
        guard var folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
}

extension HeldDraft {
    init(_ composer: Composer, id: UUID) {
        self.id = id
        kind = Self.name(composer.kind)
        account = composer.from
        alias = composer.alias?.address
        to = composer.to
        cc = composer.cc
        bcc = composer.bcc
        alwaysBcc = composer.alwaysBcc
        typingTo = composer.typingTo
        typingCc = composer.typingCc
        typingBcc = composer.typingBcc
        subject = composer.subject
        written = composer.written
        text = composer.text
        signature = composer.signature.map { Signature(id: $0.id, html: $0.html, saved: $0.saved) }
        signatureText = composer.signatureText
        quoted = composer.quoted
        quoteHtml = composer.quoteHtml
        files = composer.files.map { File(name: $0.name, mime: $0.mime, bytes: $0.bytes, isOwnKey: $0.isOwnKey) }
        kept = composer.kept.map {
            Kept(messageId: $0.messageId, attachmentId: $0.attachmentId, name: $0.name, mime: $0.mime, size: $0.size)
        }
        let home = composer.replyHome
        reply = composer.reply.map {
            Reply(threadId: $0.threadId, messageId: $0.messageId, references: $0.references, homeAccount: home?.account, homeThread: home?.thread)
        }
        draftID = composer.draftID
        scheduledFor = composer.scheduledFor
        isOffSchedule = composer.schedule == .off
        scheduledTo = composer.scheduledTo.sorted()
        protection = composer.protection.map { Protection(sign: $0.sign, encrypt: $0.encrypt, isSmime: $0.scheme == .smime) }
        hasDefaults = composer.defaultsOf == composer.from
        wantsKey = composer.wantsKey
    }

    /// The message again, still to be saved. `alias`: the account's own of the address it was
    /// from.
    func composer(alias known: Account.Alias?) -> Composer {
        let composer = Composer(kind: Self.kind(kind), from: account)
        composer.alias = known
        composer.to = to
        composer.cc = cc
        composer.bcc = bcc
        composer.alwaysBcc = alwaysBcc
        composer.typingTo = typingTo
        composer.typingCc = typingCc
        composer.typingBcc = typingBcc
        composer.showsCcBcc = !composer.ccAndBccAreEmpty
        composer.subject = subject
        composer.written = written
        composer.text = text
        composer.signature = signature.map { Composer.Signature(id: $0.id, html: $0.html, saved: $0.saved) }
        composer.signatureText = signatureText
        composer.quoted = quoted
        composer.quoteHtml = quoteHtml
        composer.files = files.map { Composer.File(name: $0.name, mime: $0.mime, bytes: $0.bytes, isOwnKey: $0.isOwnKey) }
        composer.kept = kept.map {
            AttachmentInfo(messageId: $0.messageId, attachmentId: $0.attachmentId, name: $0.name, mime: $0.mime, size: $0.size)
        }
        composer.reply = reply.map { ReplyRef(threadId: $0.threadId, messageId: $0.messageId, references: $0.references) }
        if let account = reply?.homeAccount, let thread = reply?.homeThread { composer.replyHome = (account: account, thread: thread) }
        composer.draftID = draftID
        composer.scheduledFor = scheduledFor
        composer.schedule = isOffSchedule == true ? .off : .listed
        composer.scheduledTo = Set(scheduledTo ?? [])
        composer.isKeptDraft = draftID != nil
        composer.protection = protection.map {
            MessageProtection(sign: $0.sign, encrypt: $0.encrypt, scheme: $0.isSmime ? .smime : .openPgp)
        }
        composer.defaultsOf = hasDefaults ? account : nil
        composer.wantsKey = wantsKey
        composer.heldAs = id
        composer.isClosed = true
        composer.changed()
        return composer
    }

    private static func name(_ kind: Composer.Kind) -> String {
        switch kind {
        case .new: "new"
        case .reply: "reply"
        case .replyAll: "replyAll"
        case .forward: "forward"
        case .draft: "draft"
        }
    }

    private static func kind(_ name: String) -> Composer.Kind {
        switch name {
        case "reply": .reply
        case "replyAll": .replyAll
        case "forward": .forward
        case "draft": .draft
        default: .new
        }
    }
}
