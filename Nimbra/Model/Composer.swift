import Foundation
import NimbraCore
import Observation

/// A message being written: new, an answer, a saved draft or a `mailto:` link. Owned by
/// `AppModel.composer` while the composer is up, and by an `OutboxItem` while it is held
/// for Undo send, so Undo brings back exactly what was written.
@Observable
final class Composer: Identifiable {
    /// How it started, for the title.
    nonisolated enum Kind: Hashable, Sendable {
        case new, reply, replyAll, forward, draft
    }

    /// The signature under what is written, kept apart from it as on the Mac.
    nonisolated struct Signature: Hashable, Sendable {
        /// The account's signature it is, when known (a reopened draft's may not be).
        var id: String?
        /// Already cleaned by the engine: safe to show and send. Edited for this message
        /// alone, it is what the editor's page kept of it (`ComposeEditor`).
        var html: String
        /// The saved signature's HTML it started as, so an edit for this message can be
        /// told and reset; nil when unknown (a reopened draft's).
        var saved: String?

        init(id: String?, html: String, saved: String? = nil) {
            self.id = id
            self.html = html
            self.saved = saved
        }

        /// One of the account's signatures, as saved.
        init(_ info: SignatureInfo) {
            self.init(id: info.id, html: info.html, saved: info.html)
        }

        /// Edited for this message: no longer the saved signature it came from (which
        /// stays as it is in Settings).
        var isEdited: Bool {
            saved.map { $0 != html } ?? false
        }

        /// The saved signature again, in place of the one edited for this message.
        var reset: Signature {
            Signature(id: id, html: saved ?? html, saved: saved)
        }
    }

    /// A file attached from this iPhone.
    nonisolated struct File: Identifiable, Hashable, Sendable {
        var id = UUID()
        var name: String
        var mime: String
        var bytes: Data
        /// The account's public key (`Composer.attachKey`), not a file the person picked.
        var isOwnKey = false
    }

    let id = UUID()
    var kind: Kind
    /// The account it is sent from: picked in From, never the account the inbox shows.
    var from: Account.ID
    /// The account's alias it is from (From shows its address, and its name goes with it);
    /// nil for the account's own address.
    var alias: Account.Alias?
    var to: [String] = []
    var cc: [String] = []
    var bcc: [String] = []
    /// The addresses in Bcc that are there because its account always sends them a copy
    /// (`applyAlwaysBcc`): they go with the account when From changes.
    var alwaysBcc: [String] = []
    // MARK: Protection
    /// What it asks for, signed or encrypted: its account's defaults, what was picked, what
    /// its draft was saved with. It is saved and sent with all of it or not at all
    /// (`AppModel+Protection`).
    var protection: MessageProtection?
    /// The account whose defaults are in `protection`; until it is `from`, nothing is saved
    /// or sent (`ensureProtection`).
    var defaultsOf: Account.ID?
    /// What the account in From signs and encrypts with, once read.
    var security: AccountSecurity?
    /// That account's public key as a file, once read, when it has one.
    @ObservationIgnored var ownKey: OutgoingFile?
    /// Attach my public key as picked for this message; nil: as its account's setting says.
    @ObservationIgnored var wantsKey: Bool?
    /// Why it was not sent as it asks, until the person decides.
    var block: ProtectionBlock?
    /// The missing keys were found: it can be sent encrypted now.
    var foundKeys = false
    /// Why its last save was refused, until one works.
    @ObservationIgnored var saveRefused: MailError?
    /// What is typed in To, Cc and Bcc and is not a chip yet.
    var typingTo = ""
    var typingCc = ""
    var typingBcc = ""
    var showsCcBcc = false
    var subject = ""
    /// What was written, as the editor's HTML (a `<div>` per line, as on the Mac).
    var written = ""
    /// What was written, as text.
    var text = ""
    /// The HTML of the template it starts with, until the editor's page takes it
    /// (`ComposeEditorModel.insertTemplate`), which then says what is written.
    @ObservationIgnored var template: String?
    var signature: Signature?
    /// The signature as text, as the editor shows it (for the text part).
    var signatureText = ""
    /// The earlier message, as text, folded under what is written; added when sent.
    var quoted: String?
    /// A saved draft's own quote block, exactly as it was in its HTML (`draftParts`): saved
    /// and sent as it is under what was written, so it is never rebuilt from `quoted`, and
    /// goes out once however many times the draft is saved. Nil for a new message.
    var quoteHtml: String?
    /// Files already on the message (a forward's, a draft's).
    var kept: [AttachmentInfo] = []
    var files: [File] = []
    var reply: ReplyRef?
    /// Another time it asks for, for an invitation: said on the invitation once it is sent.
    nonisolated struct AnotherTime: Hashable, Sendable {
        /// The event's `uid`.
        var event: String
        var time: Date
    }

    var asks: AnotherTime?
    /// The conversation a reply or forward answers: marked done once it is sent when
    /// Settings › Composing says so (`doneAfterAnswer`).
    var answers: MailThread.ID?
    /// A reply's own account and its thread there, once From changed: from another account
    /// it goes without the thread (its reply headers still thread it for whoever gets it),
    /// and back home it has it again, as on the Mac.
    var replyHome: (account: Account.ID, thread: String)?
    /// Its draft in the account's Drafts, once saved.
    var draftID: String?
    /// When its draft goes by itself, while it is on the Send later list: its saves keep that
    /// time, and it never goes while it is written (`AppModel+ScheduledWriting`). Also while it
    /// is `off` the list: the time it is to have again.
    var scheduledFor: Date?
    var schedule = Schedule.listed
    /// Who the version on the list goes to, as `addressees`.
    @ObservationIgnored var scheduledTo: Set<String> = []
    /// It is being taken off the list (`AppModel.takeOffList`).
    @ObservationIgnored var leaving: Task<MailError?, Never>?
    /// To, Cc and Bcc as they were at the last change (`AppModel.composerChanged`).
    @ObservationIgnored var seenChips: [[String]] = []
    /// The Drafts thread it was opened from, and then the one its last save put it in.
    var listedAs: MailThread.ID?
    /// The user chose to keep it as a draft: opened from Drafts, or saved with Save draft.
    /// Closing it then saves it without asking again, as on the Mac.
    var isKeptDraft = false
    /// When its draft was last known to be in Drafts (opened from there, or saved), and
    /// when that was last asked (`checkDraft`).
    @ObservationIgnored var inDraftsAt: Date?
    @ObservationIgnored var checkedAt: Date?
    /// Something to say under the fields: why it was not sent, a file too large.
    var notice: String?
    var isSending = false
    /// A draft save is out; `resave` asks for another once it is back.
    @ObservationIgnored var isSaving = false
    @ObservationIgnored var resave = false
    /// Closed unsaved, it came back once to be fixed: the next time it is only kept.
    @ObservationIgnored var hasComeBack = false
    /// Names it among the messages kept on disk until they are saved (`HeldDraftStore`).
    @ObservationIgnored var heldAs: UUID?
    /// The edits and the time of what was last written there, and that writing: one at a time,
    /// in order (`AppModel.keepOnDisk`).
    @ObservationIgnored var keptEdits: Int?
    @ObservationIgnored var keptAt: Date?
    @ObservationIgnored var keeping: Task<Bool, Never>?
    /// A toast offers to open it (`AppModel.offerKept`), until it is shown some other way.
    @ObservationIgnored var isOffered = false
    /// It was closed (`AppModel.close`): what still comes from its page is saved at once.
    @ObservationIgnored var isClosed = false

    /// Edits since it opened, and the last that was saved.
    private(set) var edits = 0
    var savedEdits = 0

    nonisolated enum Field: Hashable, Sendable { case to, cc, bcc }

    /// Where a message with a time (`scheduledFor`) is.
    nonisolated enum Schedule: Hashable, Sendable {
        /// On the Send later list.
        case listed
        /// Nimbra took it off: as it is now it cannot go, or not yet.
        case off
        /// It should be off the list, and could not be taken off: it still goes as it was.
        case stuck
    }

    init(kind: Kind, from: Account.ID) {
        self.kind = kind
        self.from = from
    }

    /// Something changed: it is saved once typing pauses.
    func changed() {
        edits += 1
    }

    var isDirty: Bool { edits != savedEdits }

    /// Changed since its last save, with something to save. An emptied message still is while
    /// it is scheduled: what was in it is not to go.
    var needsSave: Bool { isDirty && (hasContent || isScheduled) }

    /// It goes by itself, as it was last saved.
    var isScheduled: Bool { scheduledFor != nil && schedule != .off }

    /// Someone the version on the list goes to is not in that field any more.
    var dropsSomeone: Bool { isScheduled && draftID != nil && !scheduledTo.isSubset(of: addressees) }

    /// Everyone it goes to as it is, each with their field: one moved to Bcc is out of To.
    var addressees: Set<String> {
        Recipients.addressees(
            to: Recipients.field(to, typing: typingTo), cc: Recipients.field(cc, typing: typingCc), bcc: Recipients.field(bcc, typing: typingBcc)
        )
    }

    /// Anything typed or attached. The addresses its account always puts in Bcc and its own
    /// public key are neither.
    var hasContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || TemplateText.hasPicture(written)
            || !(to + cc + bcc.filter { !Self.holds($0, in: alwaysBcc) }).isEmpty
            || [typingTo, typingCc, typingBcc].contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            || !subject.trimmingCharacters(in: .whitespaces).isEmpty
            || files.contains { !$0.isOwnKey } || !kept.isEmpty
    }

    /// It opens with the cursor in the message: a reply that has who it goes to and nothing
    /// written yet. One that comes back with its words (Undo send) is there to be read first.
    var startsInMessage: Bool {
        (kind == .reply || kind == .replyAll) && !to.isEmpty && written.isEmpty
    }

    func chips(_ field: Field) -> [String] {
        switch field {
        case .to: to
        case .cc: cc
        case .bcc: bcc
        }
    }

    /// Where a field's typing is kept.
    static func typing(_ field: Field) -> ReferenceWritableKeyPath<Composer, String> {
        switch field {
        case .to: \.typingTo
        case .cc: \.typingCc
        case .bcc: \.typingBcc
        }
    }

    /// Cc and Bcc have nothing in them, typed or as chips: hiding them again hides no one.
    var ccAndBccAreEmpty: Bool {
        [Field.cc, .bcc].allSatisfy { field in
            chips(field).isEmpty && self[keyPath: Self.typing(field)].trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    /// Makes chips of the finished addresses typed in a field (`all`: the last one too).
    func chipify(_ field: Field, all: Bool) {
        let typed = self[keyPath: Self.typing(field)]
        let found = Recipients.chipify(typed, into: chips(field), all: all)
        if found.chips != chips(field) { setChips(found.chips, field) }
        if found.rest != typed { self[keyPath: Self.typing(field)] = found.rest }
    }

    /// Adds an address picked from the suggestions, in place of what was typed.
    func add(_ address: String, to field: Field) {
        if !chips(field).contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) {
            setChips(chips(field) + [address], field)
        }
        self[keyPath: Self.typing(field)] = ""
    }

    func setChips(_ chips: [String], _ field: Field) {
        switch field {
        case .to: to = chips
        case .cc: cc = chips
        case .bcc: bcc = chips
        }
    }

    /// From changed from `old` to `from`: a reply keeps its thread only from its own
    /// account (the engine sends one with an empty thread id as a new thread there).
    func followReplyHome(from old: Account.ID) {
        guard var reply else { return }
        if replyHome == nil, !reply.threadId.isEmpty {
            replyHome = (account: old, thread: reply.threadId)
        }
        if let replyHome {
            reply.threadId = replyHome.account == from ? replyHome.thread : ""
        }
        self.reply = reply
    }

    /// Puts the addresses its account always sends a copy to in Bcc, in place of those of the
    /// account it was from before, as on the Mac: each one shows and can be removed, and one
    /// already in To, Cc or Bcc is not there twice. Called when the message opens and when
    /// From changes account, so one removed for this message does not come back by itself.
    func applyAlwaysBcc(_ addresses: [String]) {
        bcc.removeAll { Self.holds($0, in: alwaysBcc) }
        alwaysBcc = []
        for address in addresses where !Self.holds(address, in: to + cc + bcc) {
            bcc.append(address)
            alwaysBcc.append(address)
        }
        if !alwaysBcc.isEmpty { showsCcBcc = true }
    }

    /// A reopened draft has its Bcc as it was saved, so nothing is added; the ones that are
    /// its account's still go with the account when From changes.
    func recallAlwaysBcc(_ addresses: [String]) {
        alwaysBcc = addresses.filter { Self.holds($0, in: bcc) }
    }

    /// Whether `address` is one of `chips`, which may have a name before it ("Ana <a@b.co>").
    private static func holds(_ address: String, in chips: [String]) -> Bool {
        let bare = Recipients.address(of: address)
        return chips.contains { Recipients.address(of: $0).caseInsensitiveCompare(bare) == .orderedSame }
    }

    /// Every address in the fields, for suggestions to leave out.
    var present: [String] { to + cc + bcc }

    /// Total size of what is attached, in bytes.
    var attachmentBytes: Int64 {
        files.reduce(0) { $0 + Int64($1.bytes.count) } + kept.reduce(0) { $0 + Int64($1.size) }
    }

    /// The message as it is saved or sent: the text part (what was written, the
    /// signature after "-- ", the quote) and the HTML part the engine builds.
    var outgoing: OutgoingMessage {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let signatureText = signatureText.trimmingCharacters(in: .whitespacesAndNewlines)
        if signature != nil, !signatureText.isEmpty {
            body += "\n\n-- \n" + signatureText
        }
        if let quoted {
            body += "\n\n" + quoted
        }
        return OutgoingMessage(
            to: Recipients.field(to, typing: typingTo),
            cc: Recipients.field(cc, typing: typingCc),
            bcc: Recipients.field(bcc, typing: typingBcc),
            subject: subject,
            body: body,
            html: quoteHtml.map { messageHtmlQuoting(written: written, signature: signature?.html, quote: $0) }
                ?? messageHtml(written: written, signature: signature?.html, quoted: quoted),
            files: files.map { OutgoingFile(name: $0.name, mime: $0.mime, bytes: $0.bytes) },
            kept: kept,
            reply: reply,
            from: alias.map { NimbraCore.Person(name: $0.name, address: $0.address) },
            protection: protection
        )
    }
}

extension Composer {
    /// A draft's parts back in a composer: its fields, what was written without the quote,
    /// and the signature it was saved with, kept apart. A draft with a quote keeps that
    /// quote's HTML as it was (`draftParts`), as the Mac does.
    convenience init(draft: DraftMessage, from: Account.ID) {
        self.init(kind: .draft, from: from)
        to = Recipients.chips(draft.to)
        cc = Recipients.chips(draft.cc)
        bcc = Recipients.chips(draft.bcc)
        showsCcBcc = !cc.isEmpty || !bcc.isEmpty
        subject = draft.subject
        // As it was saved, Off too: its account's defaults are for new messages.
        protection = draft.protection?.orNone
        defaultsOf = from
        let html = draft.html ?? textToHtml(text: draft.body)
        let parts: DraftParts
        if draft.quoted != nil, let quote = draftParts(html: html) {
            // `written` comes without the wrapper and line breaks around it.
            quoteHtml = quote.quote
            parts = splitDraftHtml(html: quote.written)
            written = parts.written
        } else {
            parts = splitDraftHtml(html: html)
            written = Self.unwrapped(parts.written)
        }
        signature = parts.signature.map { Signature(id: nil, html: $0) }
        quoted = draft.quoted
        kept = draft.attachments
        reply = draft.reply
        draftID = draft.id
        inDraftsAt = .now
    }

    /// What was written without what `message_html` put around it: its `<div dir="ltr">`
    /// and a trailing line break. For a draft with no quote, where `draftParts` has nothing
    /// to split: `split_draft_html` leaves the wrapper, so each save would nest another.
    nonisolated static func unwrapped(_ html: String) -> String {
        var html = html
        if html.hasSuffix("</div><br>") { html.removeLast("<br>".count) }
        let open = "<div dir=\"ltr\">", close = "</div>"
        guard html.hasPrefix(open), html.hasSuffix(close) else { return html }
        let inner = String(html.dropFirst(open.count).dropLast(close.count))
        // Only when that outer div is one element: its own close is the last one.
        var depth = 0
        var rest = Substring(inner)
        while let tag = rest.firstRange(of: /<\/?div\b/) {
            depth += rest[tag].hasPrefix("</") ? -1 : 1
            if depth < 0 { return html }
            rest = rest[tag.upperBound...]
        }
        return depth == 0 ? inner : html
    }

    /// A `mailto:` link's message.
    convenience init(mailto: MailtoDraft, from: Account.ID) {
        self.init(kind: .new, from: from)
        to = mailto.to
        cc = mailto.cc
        bcc = mailto.bcc
        showsCcBcc = !cc.isEmpty || !bcc.isEmpty
        subject = mailto.subject
        written = mailto.body.isEmpty ? "" : textToHtml(text: mailto.body)
        text = mailto.body
    }
}
