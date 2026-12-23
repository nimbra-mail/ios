import Foundation
import NimbraCore

// Signing and encrypting what is written (OpenPGP and S/MIME), as the Mac does. The rule all
// of it keeps: a message asks for protection (`Composer.protection`: its account's defaults,
// what was picked, what its draft was saved with) and goes out with all of it, or stays here.
// Nothing is saved or sent before the account's defaults are read (`ensureProtection`), every
// Send asks the engine first (`sealable`), and the engine checks once more as it takes the
// message. Less is only ever what the person taps: the menu, or Send unencrypted for that one
// sending (`SendWithout`, never kept).

private nonisolated extension MailEngine {
    /// What an account signs and encrypts with, and its public key as a file (nil without one,
    /// or when it cannot be read). Keychain.
    func securityOf(_ account: Account.ID) throws -> (AccountSecurity, OutgoingFile?) {
        let security = try accountSecurity(accountId: account)
        guard security.hasOpenpgpKey else { return (security, nil) }
        return (security, (try? openpgpPublicKeyFile(accountId: account)) ?? nil)
    }
}

extension AppModel {
    // MARK: What the account asks for

    /// Adds what the new messages of the account in From ask for to the message, once per
    /// account: what it asked before stays (`MessageProtection.joined`). Answers why it could
    /// not be read (the Keychain refused): the message is then neither saved nor sent. Keychain.
    func ensureProtection(_ composer: Composer) async -> MailError? {
        while composer.defaultsOf != composer.from {
            let account = composer.from
            let read: (security: AccountSecurity, key: OutgoingFile?)
            do throws(MailError) {
                guard let host else { throw .notFound }
                read = try await host.call { try $0.securityOf(account) }
            } catch {
                return error
            }
            // From changed while it was read, or another caller was first.
            guard composer.from == account, composer.defaultsOf != account else { continue }
            composer.security = read.security
            composer.ownKey = read.key
            composer.protection = .joined(composer.protection, read.security)
            composer.defaultsOf = account
            composer.dropStaleBlock()
            let attaches = composer.wantsKey ?? (read.security.hasOpenpgpKey && attachesOwnKey(account))
            if attaches, !composer.attachKey(), read.security.hasOpenpgpKey {
                composer.notice = Self.ownKeyNotAttached
            }
        }
        return nil
    }

    /// A message about to open: what its account asks for, or why that could not be read.
    func startProtected(_ composer: Composer) async {
        if let error = await ensureProtection(composer) {
            composer.notice = refusal(error, account: composer.from)
        }
    }

    /// What the account in From has, read again for the menu; what the message asks for stays.
    /// Keychain.
    func loadSecurity(_ composer: Composer) async {
        let account = composer.from
        guard let read = await engine(for: account, work: { try $0.securityOf(account) }), composer.from == account else { return }
        composer.security = read.0
        composer.ownKey = read.1
    }

    /// Compose's menu: signs and encrypts the message, or neither ("Off"). The person's choice,
    /// kept with the message.
    func setProtection(sign: Bool, encrypt: Bool, for composer: Composer) {
        guard composer.defaultsOf == composer.from, !composer.isSending else { return }
        let asked = composer.protection?.scheme
        let security = composer.security
        let kept = asked.flatMap { scheme in security?.holds(scheme) ?? true ? scheme : nil }
        guard let scheme = kept ?? security?.scheme ?? asked else { return }
        composer.protection = MessageProtection(sign: sign, encrypt: encrypt, scheme: scheme).orNone
        composerChanged(composer)
    }

    /// Compose's Attach my public key.
    func setAttachesKey(_ on: Bool, for composer: Composer) {
        composer.wantsKey = on
        var attached = true
        if on { attached = composer.attachKey() } else { composer.detachKey() }
        composerChanged(composer)
        if !attached { composer.notice = Self.ownKeyNotAttached }
    }

    /// Settings › an account › Security › Attach my public key: its new messages carry it. Kept
    /// on this iPhone, off until turned on.
    func attachesOwnKey(_ account: Account.ID) -> Bool {
        deviceDefaults.bool(forKey: Self.attachesOwnKeyKey(account))
    }

    func setAttachesOwnKey(_ on: Bool, for account: Account.ID) {
        if on {
            deviceDefaults.set(true, forKey: Self.attachesOwnKeyKey(account))
        } else {
            deviceDefaults.removeObject(forKey: Self.attachesOwnKeyKey(account))
        }
    }

    static func attachesOwnKeyKey(_ account: Account.ID) -> String { "Security.AttachesOwnKey.\(account)" }

    // MARK: Sending

    /// The account and the message to hand the engine, as the composer asks for it, less only
    /// what the person allowed for this sending (`without`, while the message is still the one
    /// they said it of). Nil when it cannot go: the card or the notice says why. Keychain, disk.
    func sealable(_ composer: Composer, sendAt: Date?, without: SendWithout?) async -> (account: Account.ID, message: OutgoingMessage)? {
        if let error = await ensureProtection(composer) {
            composer.notice = refusal(error, account: composer.from)
            return nil
        }
        let account = composer.from
        let about = composer.about
        var message = composer.outgoing
        let allowed = without.flatMap { $0.covers(message, from: account) ? $0 : nil }
        if let allowed { message.protection = allowed.of(message.protection) }
        guard message.protection != nil else { return (account, message) }
        let asking = message
        let problem: ProtectionProblem?
        do throws(MailError) {
            guard let host else { throw .notFound }
            problem = try await host.call { try $0.protectionProblem(accountId: account, message: asking) }
        } catch {
            composer.notice = refusal(error, account: account)
            return nil
        }
        guard let problem else { return (account, message) }
        composer.block = ProtectionBlock(problem: problem, about: about, sendAt: sendAt, without: allowed)
        return nil
    }

    /// What the composer says when the engine would not take the message: the card for its
    /// protection, else a notice.
    func refused(_ error: MailError, composer: Composer, account: Account.ID, sendAt: Date?, without: SendWithout?) {
        guard case .protection(let problem) = error else {
            composer.notice = refusal(error, account: account)
            return
        }
        let allowed = without.flatMap { $0.covers(composer.outgoing, from: composer.from) ? $0 : nil }
        composer.block = ProtectionBlock(problem: problem, about: composer.about, sendAt: sendAt, without: allowed)
    }

    /// A failure in words for the composer, the connection and the sign-in noted.
    func refusal(_ error: MailError, account: Account.ID) -> String {
        switch error {
        case .invalid(let words), .failed(let words): return words
        default:
            handle(error, account: account, report: false)
            return error.message
        }
    }

    /// The card's Send unencrypted (or Send unsigned, once it does not ask to be encrypted):
    /// sends the message without that, this once, at the time it was to go. Whatever else it
    /// asks for is still checked. A message changed since the card came up is sent as Send does.
    func sendWithout(_ composer: Composer) async {
        guard let block = composer.block, !composer.isSending, !block.isLooking else { return }
        let message = composer.outgoing
        let unchanged = block.about == composer.about && block.without?.covers(message, from: composer.from) != false
        composer.block = nil
        let without = unchanged ? SendWithout(
            account: composer.from, message: message,
            encryption: block.without?.encryption == true || block.isEncrypting,
            signature: block.without?.signature == true || !block.isEncrypting
        ) : nil
        if let at = block.sendAt {
            await scheduleSend(composer, at: at, without: without)
        } else {
            await send(composer, without: without)
        }
    }

    // MARK: Find key

    /// Find key: looks for the missing keys where their owners' own domains publish them, or
    /// with `onServer` (only ever the person's own tap, once their domains have none) on
    /// keys.openpgp.org, which learns whom they write to. The message is not sent by itself
    /// after. Network.
    func findKeys(_ composer: Composer, onServer: Bool) async {
        guard let block = composer.block, block.canFind, !block.isLooking, !composer.isSending,
              !onServer || block.asksServer else { return }
        var looking = block
        looking.id = UUID()
        looking.step = onServer ? .searching : .finding
        composer.block = looking
        let account = block.about.from
        let addresses = block.missing
        var failure: MailError?
        for address in addresses {
            // The message changed, or was put away: nobody asked about these any more.
            guard composer.block?.id == looking.id else { return }
            do throws(MailError) {
                guard let host else { throw .notFound }
                _ = try await host.call { engine in
                    onServer ? try engine.searchOpenpgpKeyserver(address: address)
                        : try engine.discoverOpenpgpKey(accountId: account, address: address)
                }
            } catch {
                handle(error, account: account, report: false)
                failure = failure ?? error
            }
        }
        // The key book says who is still missing, not what the search brought.
        let missing = await engine { $0.missingOpenpgpKeys(addresses: addresses) } ?? addresses
        guard composer.block?.id == looking.id else { return }
        guard !missing.isEmpty else {
            composer.block = nil
            composer.foundKeys = true
            return
        }
        var after = block
        after.id = UUID()
        after.problem = .missingKeys(scheme: block.scheme, addresses: missing)
        if let failure {
            after.step = .failed(why: failure.message, onServer: onServer)
        } else {
            after.step = onServer ? .noneOnServer : .noneOnDomain
        }
        composer.block = after
    }

    // MARK: What could not be saved

    /// A message closed with what could not be saved is brought back with why, or kept until
    /// nothing else is written.
    func keepUnsaved(_ composer: Composer) async {
        guard let error = composer.saveRefused, composer.isDirty, composer.hasContent, composer.isClosed else { return }
        // Turning the account off keeps it itself (`putAwayComposers`); a removed one has no Drafts.
        guard !switchingAccounts.contains(composer.from), accounts.contains(where: { $0.id == composer.from }) else { return }
        composer.notice = Self.draftNotSaved(error)
        if !unsavedComposers.contains(where: { $0.id == composer.id }) { unsavedComposers.append(composer) }
        if self.composer != nil || showsSettings {
            alert = .failed(Self.draftNotSaved(error))
            return
        }
        // Its sheet is still closing: another one opens only once it has.
        try? await clock.sleep(Self.sheetCloses)
        showUnsaved()
    }

    /// A message put away while Send was still asking whether it can go, and it cannot: shown
    /// again with why, or once nothing else is written.
    func bringBack(_ composer: Composer) {
        guard self.composer?.id != composer.id, accounts.contains(where: { $0.id == composer.from }) else { return }
        if !unsavedComposers.contains(where: { $0.id == composer.id }) { unsavedComposers.append(composer) }
        if self.composer != nil || showsSettings {
            alert = composer.block.map { .protection($0.problem) } ?? composer.notice.map { .failed($0) }
        }
        showUnsaved()
    }

    /// Shows the next message that could not be saved again, once nothing else is written.
    func showUnsaved() {
        guard composer == nil, !showsSettings else { return }
        let next = unsavedComposers.firstIndex { unsaved in
            accounts.contains { $0.id == unsaved.from } && !switchingAccounts.contains(unsaved.from)
        }
        if let next { present(unsavedComposers.remove(at: next)) }
    }

    static let sheetCloses: Duration = .milliseconds(600)

    static func draftNotSaved(_ error: MailError) -> String {
        let why = error.message
        return String(localized: "Draft not saved: \(why)")
    }

    static var ownKeyNotAttached: String { String(localized: "Your public key couldn’t be attached.") }
}

extension Composer {
    /// What decides whether it can be protected as it asks.
    var about: ProtectionAbout {
        ProtectionAbout(
            from: from, alias: alias?.address.lowercased(),
            recipients: [
                Recipients.field(to, typing: typingTo), Recipients.field(cc, typing: typingCc), Recipients.field(bcc, typing: typingBcc),
            ],
            protection: protection
        )
    }

    /// A block raised for the message as it was says nothing about it once that changed, and
    /// what it was allowed to go without is for that very message.
    func dropStaleBlock() {
        guard let block else { return }
        if block.about != about {
            self.block = nil
        } else if let without = block.without, !without.covers(outgoing, from: from) {
            self.block = nil
        }
    }

    /// From changes to another account: its defaults are still to be read, and the old
    /// account's public key does not go with it.
    func leaveSecurityBehind() {
        // Asked for on the message, or kept in its draft: the new account's goes instead.
        if kind == .draft, wantsKey == nil { wantsKey = attachesKey }
        detachKey()
        security = nil
        ownKey = nil
        defaultsOf = nil
    }

    // MARK: The account's public key

    /// The account's public key goes with the message, as a file.
    var attachesKey: Bool {
        files.contains(where: \.isOwnKey) || kept.contains(where: isOwnKey)
    }

    /// Attaches it, once; false when there is none to attach.
    func attachKey() -> Bool {
        if attachesKey { return true }
        guard let ownKey else { return false }
        files.append(File(name: ownKey.name, mime: ownKey.mime, bytes: ownKey.bytes, isOwnKey: true))
        return true
    }

    func detachKey() {
        files.removeAll(where: \.isOwnKey)
        kept.removeAll(where: isOwnKey)
    }

    /// A reopened draft's file that is the account's own key, as it was attached before.
    func isOwnKey(_ file: AttachmentInfo) -> Bool {
        guard let ownKey else { return false }
        return file.name == ownKey.name && file.mime.caseInsensitiveCompare(ownKey.mime) == .orderedSame
    }
}
