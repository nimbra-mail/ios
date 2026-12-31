import Foundation
import NimbraCore

/// A message not saved to Drafts yet, open or closed, as it is kept on this iPhone until it is:
/// everything needed to go on writing it, or to save it as it asks.
nonisolated struct HeldDraft: Codable, Sendable {
    struct Signature: Codable, Sendable {
        var id: String?
        var html: String
        var saved: String?
    }

    struct File: Codable, Sendable {
        /// Names the file its bytes are in, beside the message's. Nil in one an earlier version
        /// kept: they are in `bytes`.
        var id: UUID?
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
    /// It was still being written: the next launch offers to open it.
    var wasOpen: Bool?
}

/// Where they are kept: a file each, and one for each of its attachments (written once, however
/// often the message is), readable by this app only (0700 and 0600), encrypted while
/// the iPhone is locked (complete file protection), out of every backup, and removed as soon
/// as the message is saved, sent or discarded, or its account is removed.
nonisolated struct HeldDraftStore: Sendable {
    /// Nil keeps nothing (the sample mail, previews).
    var folder: URL?

    static let app = HeldDraftStore(folder: URL.applicationSupportDirectory.appending(path: "HeldDrafts", directoryHint: .isDirectory))
    static let nowhere = HeldDraftStore(folder: nil)

    /// Writes one, over what was kept of it. Whether it is kept. Disk.
    func keep(_ draft: HeldDraft) -> Bool {
        guard let file = file(draft.id), let attachments = attachments(draft.id) else { return false }
        do {
            try prepare()
            var written = draft
            for index in written.files.indices {
                guard let id = written.files[index].id else { continue }
                try keep(written.files[index].bytes, as: id, in: attachments)
                written.files[index].bytes = Data()
            }
            try write(try JSONEncoder().encode(written), to: file)
            // Last: until then, what was kept before still names them.
            removeAttachments(in: attachments, but: Set(draft.files.compactMap(\.id?.uuidString)))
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
        let drafts = named.compactMap { try? read($0) }
        return (drafts, drafts.count == named.count)
    }

    /// Whether one is still there, readable now or not. Disk.
    func isKept(_ id: UUID) -> Bool {
        file(id).map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
    }

    func remove(_ id: UUID) {
        for item in [file(id), attachments(id)].compactMap(\.self) { try? FileManager.default.removeItem(at: item) }
    }

    /// Attachments whose message is not there, as Nimbra was closed between writing or removing
    /// the two: those left before `launch`, as one written since may be about to have its
    /// message. Disk.
    func removeLeftovers(before launch: Date) {
        guard let folder else { return }
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for item in items where item.pathExtension == Self.attachmentsKind {
            guard let message = UUID(uuidString: item.deletingPathExtension().lastPathComponent).flatMap(file),
                  !FileManager.default.fileExists(atPath: message.path(percentEncoded: false)),
                  let changed = try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  changed < launch else { continue }
            try? FileManager.default.removeItem(at: item)
        }
    }

    private static let kind = "draft"
    private static let attachmentsKind = "files"

    private func file(_ id: UUID) -> URL? {
        folder?.appending(path: "\(id.uuidString).\(Self.kind)", directoryHint: .notDirectory)
    }

    /// The folder of a message's attachments.
    private func attachments(_ id: UUID) -> URL? {
        folder?.appending(path: "\(id.uuidString).\(Self.attachmentsKind)", directoryHint: .isDirectory)
    }

    private func read(_ file: URL) throws -> HeldDraft {
        var draft = try JSONDecoder().decode(HeldDraft.self, from: Data(contentsOf: file))
        guard let attachments = attachments(draft.id) else { return draft }
        for index in draft.files.indices {
            guard let id = draft.files[index].id else { continue }
            draft.files[index].bytes = try Data(contentsOf: attachments.appending(path: id.uuidString, directoryHint: .notDirectory))
        }
        return draft
    }

    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
    }

    /// Its bytes never change: once there, they are not written again.
    private func keep(_ bytes: Data, as id: UUID, in attachments: URL) throws {
        let file = attachments.appending(path: id.uuidString, directoryHint: .notDirectory)
        guard !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        try FileManager.default.createDirectory(at: attachments, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try write(bytes, to: file)
    }

    private func removeAttachments(in attachments: URL, but kept: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: attachments, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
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
        files = composer.files.map { File(id: $0.id, name: $0.name, mime: $0.mime, bytes: $0.bytes, isOwnKey: $0.isOwnKey) }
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
        wasOpen = !composer.isClosed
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
        composer.files = files.map { Composer.File(id: $0.id ?? UUID(), name: $0.name, mime: $0.mime, bytes: $0.bytes, isOwnKey: $0.isOwnKey) }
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
