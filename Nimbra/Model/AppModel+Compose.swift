import Foundation
import NimbraCore

/// Writing: a new message, an answer (Reply, Reply all, Forward), a saved draft or a
/// `mailto:` link opens the composer (`composer`, presented by the root view). Drafts
/// save themselves once typing pauses, as on the Mac. Sending is `AppModel+Sending`.
///
/// What other areas call is in `AppModel+ComposeHooks`.
extension AppModel {
    /// The account a new message is from: the one the inbox shows, else the Space shown's
    /// default, else the default (an empty Space has no account of its own).
    var defaultFrom: Account.ID? {
        let fallback = accounts.first(where: \.isDefault)?.id ?? accounts.first?.id
        if isInEmptySpace { return fallback }
        return accountID ?? spaceDefaultAccountID ?? fallback
    }

    /// The accounts the From menu offers: the Space shown's, and the one a message is from
    /// when it is another Space's (a reply to its mail).
    func fromAccounts(including from: Account.ID) -> [Account] {
        var listed = spaceAccounts
        if !listed.contains(where: { $0.id == from }), let current = account(from) { listed.append(current) }
        return listed
    }

    // MARK: Opening (`compose`, `startAnswer`, `openDraft`, `openMailto` are in
    // `AppModel+ComposeHooks`)

    /// Shows a composer; one that was open is kept as a draft.
    func present(_ composer: Composer) {
        if let open = self.composer, open.id != composer.id {
            // One composer at a time: what was open is kept as a draft.
            close(open)
        }
        composer.isClosed = false
        composer.isOffered = false
        self.composer = composer
    }

    // MARK: Closing

    /// The composer, for the root view's sheet: swiping it away closes it, and what was
    /// written is saved to Drafts.
    var presentedComposer: Composer? {
        get { composer }
        set {
            if let newValue {
                newValue.isClosed = false
                composer = newValue
            } else if let composer {
                close(composer)
            }
        }
    }

    /// Closes the composer; what was written is still saved to Drafts, and Drafts shows it
    /// at once (also when it was saved in the background while typing).
    func close(_ composer: Composer) {
        if self.composer?.id == composer.id { self.composer = nil }
        draftSaves.removeValue(forKey: composer.id)?.cancel()
        guard !composer.isSending else { return }
        composer.isClosed = true
        // Turning its account off waits for this save.
        let closing = UUID()
        closingComposers[closing] = composer
        Task {
            if composer.needsSave { await saveDraft(composer) }
            // A save still out finishes first, so Drafts lists what it saved.
            while composer.isSaving { try? await clock.sleep(.milliseconds(200)) }
            // Not saved: it is kept until it can be, or comes back to be fixed
            // (`AppModel+HeldDrafts`).
            forgetIfSaved(composer)
            await keepUnsaved(composer)
            tellNotScheduled(composer)
            closingComposers[closing] = nil
            showUnsaved()
            guard composer.draftID != nil else { return }
            await refreshDrafts(composer.from)
        }
    }

    /// Lists the account's Drafts again where it is shown, so a draft's row has what was
    /// last saved. Network.
    func refreshDrafts(_ account: Account.ID) async {
        for key in listings.keys where key.account == account && key.mailbox == .drafts {
            await refresh(key)
        }
    }

    /// Closes the composer and deletes its draft.
    func discard(_ composer: Composer) {
        if self.composer?.id == composer.id { self.composer = nil }
        draftSaves.removeValue(forKey: composer.id)?.cancel()
        composer.resave = false
        unsavedComposers.removeAll { $0.id == composer.id }
        forgetHeld(composer)
        if composer.scheduledFor != nil { discardingComposers.append(composer) }
        Task {
            defer { discardingComposers.removeAll { $0.id == composer.id } }
            // A save that is out finishes first, so its draft is the one deleted.
            while composer.isSaving { try? await clock.sleep(.milliseconds(200)) }
            showUnsaved()
            guard let draft = composer.draftID else { return }
            forgetDraft(draft)
            await deleteDraft(draft, of: composer.from, scheduled: composer.scheduledFor != nil)
        }
    }

    /// Forgets a draft saved here (`followDraft`) once it is sent or discarded: no row
    /// opens it by its id any more.
    func forgetDraft(_ draft: String) {
        savedDrafts = savedDrafts.filter { $0.value != draft }
    }

    // MARK: Drafts that save themselves

    /// Something in the composer changed: its draft is saved once typing pauses (longer
    /// with attachments, which make every save an upload), as on the Mac. At once when who a
    /// scheduled message goes to changed: it is not to go to someone taken out.
    func composerChanged(_ composer: Composer) {
        composer.changed()
        composer.notice = nil
        composer.foundKeys = false
        composer.dropStaleBlock()
        // Its page's last words came after it closed: saved now, not after a pause.
        guard !composer.isClosed else { return close(composer) }
        let chips = [composer.to, composer.cc, composer.bcc]
        let isAddressedAnew = composer.scheduledFor != nil && (chips != composer.seenChips || composer.dropsSomeone)
        composer.seenChips = chips
        if isAddressedAnew {
            draftSaves.removeValue(forKey: composer.id)?.cancel()
            Task { await saveDraft(composer) }
            return
        }
        let pause: Duration = composer.files.isEmpty && composer.kept.isEmpty ? .milliseconds(2500) : .seconds(10)
        draftSaves[composer.id]?.cancel()
        draftSaves[composer.id] = Task { [clock] in
            do { try await clock.sleep(pause) } catch { return }
            await self.saveDraft(composer)
        }
    }

    /// Saves the composer's message to its account's Drafts, new or over its draft.
    /// `explicit` saves even what has not changed (Send later needs the draft). One that asks
    /// to be signed or encrypted is saved so or not at all, and never before what its account
    /// asks for is known.
    func saveDraft(_ composer: Composer, explicit: Bool = false) async {
        guard !composer.isSending else { return }
        defer { keepAfterSave(composer) }
        // Before all else, also a save still out: what is on the list goes to someone taken out.
        if composer.dropsSomeone, let error = await takeOffList(composer), !composer.isSaving {
            handle(error, account: composer.from, report: false)
            composer.saveRefused = error
            return
        }
        guard !composer.isSending else { return }
        if composer.isSaving {
            composer.resave = true
            return
        }
        guard explicit || composer.needsSave else { return }
        composer.isSaving = true
        composer.resave = false
        composer.saveRefused = nil
        if let error = await ensureProtection(composer) {
            if error.isAboutProtection { await takeOffList(composer) }
            composer.isSaving = false
            handle(error, account: composer.from, report: false)
            composer.saveRefused = error
            composer.notice = Self.draftNotSaved(error)
            return
        }
        // Taken out since, or still on its way off: over before what is saved is looked at.
        while composer.leaving != nil || composer.dropsSomeone {
            guard let error = await takeOffList(composer) else { continue }
            composer.isSaving = false
            handle(error, account: composer.from, report: false)
            composer.saveRefused = error
            return
        }
        let account = composer.from
        let message = composer.outgoing
        let draftID = composer.draftID
        let isScheduled = composer.scheduledFor != nil
        let edits = composer.edits
        var saved: SavedDraft?
        do throws(MailError) {
            guard let host else { throw .notFound }
            if isScheduled, let draftID {
                switch await saveScheduled(message, draft: draftID, of: composer, account: account) {
                case .success(let draft): saved = draft
                case .failure(let error): throw error
                }
            } else {
                saved = try await host.call { try $0.saveDraft(accountId: account, draftId: draftID, message: message) }
            }
        } catch {
            handle(error, account: account, report: false)
            composer.saveRefused = error
            // Said at once when it is about its protection; anything else is tried again as
            // it changes, and said if the message closes unsaved (`keepUnsaved`).
            if message.protection != nil, error != .offline { composer.notice = Self.draftNotSaved(error) }
        }
        composer.isSaving = false
        if let saved {
            reached(account)
            if composer.from != account {
                // From changed while it was saving: that draft is in the other account's
                // Drafts. Delete it there; the next save is from the account picked.
                Task { await deleteDraft(saved.id, of: account, scheduled: isScheduled) }
                composer.draftID = nil
                composer.scheduledFor = nil
                composer.schedule = .listed
                composer.resave = true
            } else {
                composer.draftID = saved.id
                composer.savedEdits = max(composer.savedEdits, edits)
                composer.inDraftsAt = clock.now()
                followDraft(saved, of: composer)
                if !composer.isDirty { forgetHeld(composer) }
            }
            // Changed since: what is on disk may name no draft, or another. Said there now, or a
            // launch after this would save it as one more.
            if composer.heldAs != nil, composer.needsSave { startKeeping(composer) }
        }
        if composer.resave, !composer.isSending {
            await saveDraft(composer)
        }
    }

    // MARK: A draft changed elsewhere

    /// How often an open composer's draft is asked about, as on the Mac.
    static let draftCheckInterval: Duration = .seconds(15)

    /// Asks now and then, while the composer is open, whether its draft is still in Drafts
    /// (`checkDraft`). Ends when its task is cancelled.
    func watchDraft(_ composer: Composer) async {
        while !Task.isCancelled {
            do { try await clock.sleep(Self.draftCheckInterval) } catch { return }
            await checkDraft(composer)
        }
    }

    /// Whether the composer's draft is still in Drafts, as the Mac asks while a draft is
    /// open: at most every 15 seconds after its last save, never while it saves or sends.
    /// Deleted or sent from another device since, it says so, and what is written from then
    /// on is saved as a new draft. Unknown (offline) says nothing: asked again later. Network.
    func checkDraft(_ composer: Composer) async {
        let now = clock.now()
        guard !composer.isSaving, !composer.isSending, let draft = composer.draftID else { return }
        let last = max(composer.inDraftsAt ?? .distantPast, composer.checkedAt ?? .distantPast)
        guard now.timeIntervalSince(last) >= Double(Self.draftCheckInterval.components.seconds) else { return }
        composer.checkedAt = now
        let account = composer.from
        let thread = composer.listedAs.flatMap { $0.account == account ? $0.thread : nil }
        let savedAt = (composer.inDraftsAt ?? now).milliseconds
        let state = try? await host?.call { try $0.draftState(accountId: account, draftId: draft, threadId: thread, savedAtMs: savedAt) }
        // Saved since (a new draft, or the same again): that save knows better.
        guard let state, state != .saved, !composer.isSaving, composer.draftID == draft, composer.from == account else { return }
        if composer.scheduledFor != nil {
            // Its draft is gone, and what is written on is another one: that has no time.
            Task {
                await engine(for: account) { try $0.cancelScheduled(accountId: account, draftId: draft) }
                await scheduledChanged(account)
            }
            composer.scheduledFor = nil
            composer.schedule = .listed
        }
        composer.draftID = nil
        composer.listedAs = nil
        forgetDraft(draft)
        // Not saved any more: closing or the next edit saves it as a new draft.
        composer.savedEdits = composer.edits - 1
        composer.notice = switch state {
        case .sentElsewhere: String(localized: "This message was already sent from another device. Keep writing to save your changes as a new draft.")
        default: String(localized: "This draft was deleted from another device. Keep writing to save it as a new draft.")
        }
    }

    /// Where a save put the draft: Gmail gives a draft that is not a reply a new thread at
    /// every save, so its row in Drafts (the one listed now, and the one listed once Drafts
    /// is listed again) opens it by its draft id, as on the Mac.
    func followDraft(_ saved: SavedDraft, of composer: Composer) {
        guard !saved.threadId.isEmpty else { return }
        let thread = MailThread.ID(account: composer.from, thread: saved.threadId)
        if let listed = composer.listedAs, listed.account == composer.from {
            savedDrafts[listed] = saved.id
        }
        savedDrafts[thread] = saved.id
        composer.listedAs = thread
    }

    // MARK: From and the signature

    /// Sends the message from another account or one of its aliases (From), with the
    /// signature the new address starts with when it had the one the old address starts
    /// with (or none). One edited for this message stays, as on the Mac: only choosing
    /// another signature replaces it. Another address of the same account keeps the draft
    /// where it is.
    func setFrom(_ account: Account.ID, alias: Account.Alias? = nil, for composer: Composer) async {
        let old = composer.from
        let oldAlias = composer.alias
        guard old != account || oldAlias != alias else { return }
        // Another account's draft is another one: this one is not to go by itself any more.
        let wasScheduled = old != account && composer.scheduledFor != nil
        if wasScheduled, !composer.isSaving {
            guard await unschedule(composer), composer.from == old else { return }
        }
        let oldStart = await startingSignature(for: old, alias: oldAlias)
        composer.alias = alias
        composer.from = account
        // MARK: Protection: before anything waits, so no save goes by the old account's.
        if old != account { composer.leaveSecurityBehind() }
        if composer.signature?.isEdited != true, composer.signature == nil || composer.signature?.id == oldStart?.id {
            composer.signature = await startingSignature(for: account, alias: alias)
        }
        guard old != account else {
            composerChanged(composer)
            return
        }
        composer.followReplyHome(from: old)
        composer.applyAlwaysBcc(self.account(account)?.alwaysBcc ?? [])
        if let draft = composer.draftID, !composer.isSaving {
            // Its draft moves with it: out of the old account's Drafts.
            composer.draftID = nil
            composer.listedAs = nil
            forgetDraft(draft)
            Task { await engine(for: old) { try $0.deleteDraft(accountId: old, draftId: draft) } }
        }
        composerChanged(composer)
        if wasScheduled { composer.notice = String(localized: "It is no longer scheduled.") }
        await startProtected(composer)
    }

    /// The account's signatures (Settings makes them). Disk.
    func signatures(for account: Account.ID) async -> [SignatureInfo] {
        await engine(for: account) { $0.signatures(accountId: account) } ?? []
    }

    func setSignature(_ signature: SignatureInfo?, for composer: Composer) {
        composer.signature = signature.map { Composer.Signature($0) }
        if signature == nil { composer.signatureText = "" }
        composerChanged(composer)
    }

    /// The signature as edited in the message for it alone (`html` as the editor's page
    /// kept it), the saved one unchanged.
    func editSignature(html: String, for composer: Composer) {
        guard var signature = composer.signature, signature.html != html else { return }
        signature.html = html
        composer.signature = signature
        composerChanged(composer)
    }

    /// The saved signature again, in place of the one edited for this message.
    func resetSignature(for composer: Composer) {
        guard let signature = composer.signature, signature.isEdited else { return }
        composer.signature = signature.reset
        composerChanged(composer)
    }

    /// The signature a message from the account, or from its alias, starts with: the
    /// alias's own when one was chosen, else the account's default. Memory.
    func startingSignature(for account: Account.ID, alias: Account.Alias?) async -> Composer.Signature? {
        let from = alias?.address
        return await engine(for: account) { $0.signatureFor(accountId: account, from: from) }?
            .map { Composer.Signature($0) }
    }

    // MARK: Addresses

    /// Who to suggest for what is typed in a field, best first: never the user's own
    /// addresses nor anyone already in the message. Disk.
    func suggestions(for query: String, in composer: Composer) async -> [Person] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let account = composer.from
        let present = composer.present
        let found = await engine(for: account) {
            try $0.suggestContacts(accountId: account, query: query, present: present)
        } ?? []
        return found.prefix(5).map(Person.init)
    }

    // MARK: Attachments

    /// Attachments can be 25 MB in total (the engine refuses more when sending: its
    /// `ATTACHMENT_LIMIT`, which the FFI does not export).
    static let attachmentLimit: Int64 = 25 * 1024 * 1024

    /// Attaches files, unless they would go over the limit: then nothing is attached and
    /// the composer says so.
    func attach(_ files: [Composer.File], to composer: Composer) {
        let adding = files.reduce(Int64(0)) { $0 + Int64($1.bytes.count) }
        guard composer.attachmentBytes + adding <= Self.attachmentLimit else {
            composer.notice = String(localized: "Attachments can be 25 MB in total.")
            return
        }
        composer.files += files
        composerChanged(composer)
    }

    func removeFile(_ id: Composer.File.ID, from composer: Composer) {
        if composer.files.contains(where: { $0.id == id && $0.isOwnKey }) { composer.wantsKey = false }
        composer.files.removeAll { $0.id == id }
        composerChanged(composer)
    }

    func removeKept(_ attachment: AttachmentInfo, from composer: Composer) {
        if composer.isOwnKey(attachment) { composer.wantsKey = false }
        composer.kept.removeAll { $0 == attachment }
        composerChanged(composer)
    }
}

extension Answer {
    var composerKind: Composer.Kind {
        switch self {
        case .reply: .reply
        case .replyAll: .replyAll
        // Composed as a forward: only what it starts with differs.
        case .forward, .forwardAsAttachment: .forward
        }
    }
}
