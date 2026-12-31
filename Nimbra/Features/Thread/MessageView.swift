import NimbraCore
import SwiftUI

/// A message in full: who it is from and to (tapping "to …" shows the details card), its
/// body (the original HTML in the mail view, else the reader, at the mail text size), a
/// notice while its remote images are hidden, and its files. In a conversation, tapping the
/// header folds it to one line (its arrow says so) and the line opens it again: the same
/// view either way, so the sender stays put and the body unrolls under it. A message alone
/// does not fold.
///
/// The body is laid out before it is shown (`preloads`, or once opened it stays) and unrolls
/// only once it has its height: the mail view's HTML loads in its own time, and the page
/// would otherwise open empty and jump when it came. Meanwhile, if it takes a moment,
/// a few lines stand in for it.
struct MessageView: View {
    let message: Message
    let thread: MailThread.ID
    /// A tapped link: the thread shows the address before leaving the app.
    let open: (URL) -> Void
    /// Shows a downloaded attachment in Quick Look.
    let preview: (URL) -> Void
    /// Opens a page of Settings over the thread: a key to compare, or the account's Security.
    let settings: (SettingsRoute) -> Void
    /// Shown in full, or folded to its line (the iPhone's conversation).
    var isOpen = true
    /// Folds or opens it; nil for a message alone, which does not fold.
    let toggle: (() -> Void)?
    /// Lays the body out while folded too, so it opens at once.
    var preloads = false
    @Environment(AppModel.self) private var app
    /// Debug builds show the details at launch, for screenshots: `-ThreadState details`.
    @State private var showsDetails = DemoLaunch.string("ThreadState") == "details"
    /// It has been open: its body stays laid out, folded or not.
    @State private var wasOpen = false
    // MARK: Signing and encrypting
    @State private var showsSecurity = false
    /// The key to compare once the Security sheet has closed: one sheet at a time.
    @State private var comparing: String?
    /// The attached keys added from here, by attachment.
    @State private var addedKeys: Set<String> = []
    @State private var isAddingKey = false
    /// The mail view has its height (the HTML has loaded).
    @State private var htmlIsReady = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isOpen && !bodyIsReady {
                LoadingLines()
                    .padding(.top, 14)
                    .transition(.opacity)
            }
            if isOpen || wasOpen || preloads {
                fullBody
            }
        }
        .padding(.vertical, isOpen ? 0 : 12)
        .onChange(of: isOpen, initial: true) { _, open in
            if open { wasOpen = true }
        }
        // A mail view that never says its height still shows, after a while.
        .task(id: isOpen) {
            guard isOpen, showsHTML, !htmlIsReady else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.smooth(duration: 0.35)) { htmlIsReady = true }
        }
    }

    /// The details, the body and the files: its own height when open and ready, none
    /// otherwise, clipped (the mail view's page still reaching the screen's edges).
    private var fullBody: some View {
        let shown = isOpen && bodyIsReady
        return VStack(alignment: .leading, spacing: 0) {
            seals
            details
            VStack(alignment: .leading, spacing: 14) {
                bodyParts
            }
        }
        .padding(.top, 14)
        // Its own height always, the frame cutting it short.
        .fixedSize(horizontal: false, vertical: true)
        .opacity(shown ? 1 : 0)
        .frame(height: shown ? nil : 0, alignment: .top)
        .clipShape(HorizontalBleed(horizontal: 40))
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }

    /// The body can show: the reader's at once, the mail view's once it has its height.
    private var bodyIsReady: Bool {
        !showsHTML || htmlIsReady
    }

    private var showsHTML: Bool {
        app.showsOriginal(message) && message.html != nil
    }

    /// The details card, unrolling under the header: always laid out, its height going
    /// from none to its own and clipped, so the text under it slides down with it rather
    /// than the card sliding over the header.
    private var details: some View {
        MessageDetails(message: message, thread: thread, showsPicture: showsPicture)
            .padding(.bottom, 14)
            // Its own height always, the frame cutting it short.
            .fixedSize(horizontal: false, vertical: true)
            .opacity(showsDetails ? 1 : 0)
            .frame(height: showsDetails ? nil : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(showsDetails)
            .accessibilityHidden(!showsDetails)
    }

    /// Whether the sender has a picture rather than initials; read again as the details open.
    private var showsPicture: Bool {
        app.pictures.hasPicture(address: message.from.email, authenticity: message.authenticity, ownCopy: message.ownCopy)
    }

    @ViewBuilder
    private var bodyParts: some View {
        if readerImagesDiffer {
            ReaderImagesStrip(shown: app.readerImagesShown(thread)) { app.flipReaderImages(thread) }
        } else if hidesImages {
            RemoteImagesNotice(choices: app.alwaysLoadChoices(message, in: thread)) {
                app.imagesAllowed.insert(message.id)
            } always: { choice in
                Task { await app.alwaysLoadImages(choice, for: message, in: thread) }
            }
        }
        if let changed = changedKey {
            ChangedKeyNotice(address: message.from.email) { settings(.key(changed)) }
        }
        InvitationCard(message: message, thread: thread)
        if app.preferences.attachmentsAbove {
            FilesAbove(files: message.attachments, thread: thread, preview: preview)
        }
        if message.isLocked {
            locked
        } else {
            content
                .environment(\.mailTextScale, app.preferences.textSize.scale)
        }
        if !app.preferences.attachmentsAbove {
            ForEach(message.attachments, id: \.self) { file in
                AttachmentChip(attachment: file, thread: thread, preview: preview)
            }
        }
        if let file = offeredKey {
            KeyNotice(
                icon: .key, text: Text("This message has an OpenPGP key attached. Add it to write to its owner encrypted."),
                button: "Add key"
            ) { addKey(file) }
                .disabled(isAddingKey)
        }
    }

    // MARK: Signing and encrypting

    /// What its signature and its encryption came to, under its sender.
    @ViewBuilder
    private var seals: some View {
        if let security = message.security, !security.seals.isEmpty {
            MessageSeals(security: security) { showsSecurity = true }
                .padding(.bottom, 14)
                .sheet(isPresented: $showsSecurity, onDismiss: compareKey) {
                    SecuritySheet(security: security) { fingerprint in
                        comparing = fingerprint
                        showsSecurity = false
                    }
                }
        }
    }

    /// Why it could not be decrypted, in place of its body, and the account's Security.
    private var locked: some View {
        let scheme = message.security?.scheme ?? .openPgp
        return KeyNotice(icon: .lock, text: Text(verbatim: Seal.locked.detail(scheme)), button: "Security") {
            settings(.security(thread.account))
        }
    }

    /// The fingerprint of the key it was signed with, when that took another's place.
    private var changedKey: String? {
        guard let security = message.security, security.signerKeyChanged, security.scheme == .openPgp else { return nil }
        return security.signature?.signer?.fingerprint
    }

    /// An OpenPGP key attached to it, until it is added: offered to an account that writes
    /// encrypted itself.
    private var offeredKey: Attachment? {
        guard app.accountKeys[thread.account]?.security.hasOpenpgpKey == true else { return nil }
        return message.attachments.first { file in
            isOpenpgpKeyFile(mime: file.mime) && file.size.converted(to: .bytes).value <= Double(KeyFile.limit)
                && !addedKeys.contains(file.attachmentID)
        }
    }

    private func addKey(_ file: Attachment) {
        guard !isAddingKey else { return }
        isAddingKey = true
        Task {
            if await app.addAttachedKey(file, account: thread.account) { addedKeys.insert(file.attachmentID) }
            isAddingKey = false
        }
    }

    private func compareKey() {
        guard let fingerprint = comparing else { return }
        comparing = nil
        settings(.key(fingerprint))
    }

    /// The sender and, open, who it went to under them; folded, the start of its text
    /// beside them. Its time and the fold arrow at the end.
    private var header: some View {
        HStack(spacing: 10) {
            SenderAvatar(person: message.from, authenticity: message.authenticity, ownCopy: message.ownCopy, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    // One font, scaled to the line's size when folded: a change of font
                    // would cross-fade two names, a scale moves the one.
                    Text(verbatim: app.shownFrom(message, in: thread))
                        .nimbraText(.sender)
                        .foregroundStyle(isOpen ? Color.textPrimary : Color.textSecondary)
                        .scaleEffect(isOpen ? 1 : Self.lineScale, anchor: .leading)
                        .layoutPriority(1)
                    // The name yields its room to it.
                    if message.isDraft { DraftChip().layoutPriority(2) }
                    if !isOpen {
                        Text(verbatim: message.preview)
                            .nimbraText(.subhead)
                            .foregroundStyle(Color.textTertiary)
                            .transition(.opacity)
                    }
                }
                .lineLimit(1)
                if isOpen {
                    recipientsButton
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                // A message with files carries the list's paperclip beside its time, folded
                // or open, in the same place so nothing moves as it opens.
                if !message.attachments.isEmpty {
                    AttachmentPill()
                        .scaleEffect(isOpen ? 1 : Self.lineTimeScale, anchor: .trailing)
                }
                Text(verbatim: MailDate.sent(message.date))
                    .nimbraText(.footnote)
                    .foregroundStyle(isOpen ? Color.textTertiary : Color.textFaint)
                    .lineLimit(1)
                    .fixedSize()
                    .scaleEffect(isOpen ? 1 : Self.lineTimeScale, anchor: .trailing)
                // The iPad's frame has none: there the header folds it all the same.
                if toggle != nil { FoldMark(isOpen: isOpen) }
            }
        }
        .contentShape(.rect)
        .onTapGesture { toggle?() }
        .accessibilityElement(children: isOpen ? .contain : .combine)
        .accessibilityAddTraits(isOpen ? [] : .isButton)
        .accessibilityHint(isOpen ? Text(verbatim: "") : Text("Shows the whole message"))
        .accessibilityAction(named: isOpen ? Text("Fold") : Text("Open")) { toggle?() }
    }

    /// The folded line's sender (iOS/Subhead, 15) over the open header's (iOS/Sender, 16).
    private static let lineScale: CGFloat = 15 / 16
    /// The folded line's time (iOS/Caption, 12) over the open header's (iOS/Footnote, 13).
    private static let lineTimeScale: CGFloat = 12 / 13

    /// "to …": shows or hides the details card, with its own arrow (apart from folding).
    private var recipientsButton: some View {
        Button {
            withAnimation(.smooth(duration: 0.35)) { showsDetails.toggle() }
        } label: {
            HStack(spacing: 3) {
                Text(verbatim: recipients)
                    .nimbraText(.footnote)
                    .lineLimit(1)
                Icon(.down, size: 11)
                    .rotationEffect(.degrees(showsDetails ? 180 : 0))
            }
            .foregroundStyle(Color.textTertiary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsDetails ? Text("Hides the details") : Text("Shows the details"))
    }

    @ViewBuilder
    private var content: some View {
        if app.showsOriginal(message), let html = message.html {
            MailHTMLView(html: html, images: app.loadsImages(message, in: thread), open: open) {
                withAnimation(.smooth(duration: 0.35)) { htmlIsReady = true }
            }
                // Edge to edge: the mail's own background fills the width, and its page
                // keeps the margin (`MailDocument.defaults`).
                .padding(.horizontal, -20)
        } else if message.hasNoContent {
            Text("No content")
                .nimbraText(.reading)
                .foregroundStyle(Color.textSecondary)
        } else if !message.blocks.isEmpty {
            ReaderBlocks(blocks: message.blocks, images: app.readerLoadsImages(message, in: thread), showsImages: app.readerImagesShown(thread))
        } else {
            Text(verbatim: message.body)
                .nimbraText(.reading)
                .foregroundStyle(Color.textSecondary)
                .textSelection(.enabled)
        }
    }

    /// Remote images are in the message and not loading: the notice offers them. In the
    /// reader, only while it shows images at all.
    private var hidesImages: Bool {
        if app.showsOriginal(message), let html = message.html {
            return !app.loadsImages(message, in: thread) && MailDocument.hasRemoteImages(html)
        }
        return readerHasImages && app.readerImagesShown(thread) && !app.readerLoadsImages(message, in: thread)
    }

    /// The reader shows this conversation's images otherwise than Settings says (Show
    /// images in reader mode): left out, or shown on request. Its strip offers the other
    /// way, as on the Mac; never with the privacy notice, which comes first.
    private var readerImagesDiffer: Bool {
        guard !app.showsOriginal(message), readerHasImages else { return false }
        let shown = app.readerImagesShown(thread)
        return !shown || (shown != app.readingOptions.readerImages && !hidesImages)
    }

    private var readerHasImages: Bool {
        message.blocks.contains { if case .image = $0.kind { true } else { false } }
    }

    /// "to Luan, Jonah and 1 more".
    private var recipients: String {
        let names = message.recipients.map(\.firstName)
        let shown = names.prefix(2).joined(separator: ", ")
        return names.count > 2
            ? String(localized: "to \(shown) and \(names.count - 2) more")
            : String(localized: "to \(shown)")
    }
}

/// A message's files over its text (Settings › Appearance › Show attachments): the first few,
/// and the rest a tap away, so the text is not pushed off the screen.
private struct FilesAbove: View {
    let files: [Attachment]
    let thread: MailThread.ID
    let preview: (URL) -> Void
    @State private var showsAll = false

    private static let shownAtFirst = 2

    var body: some View {
        let shown = showsAll ? files : Array(files.prefix(Self.shownAtFirst))
        let more = files.count - shown.count
        ForEach(shown, id: \.self) { file in
            AttachmentChip(attachment: file, thread: thread, preview: preview)
        }
        if more > 0 {
            Button {
                withAnimation(.smooth(duration: 0.3)) { showsAll = true }
            } label: {
                ChipLabel(title: Text("+\(more) more"), icon: .clip, isSelected: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Show \(more) more attachments"))
        }
    }
}

/// The fold arrow after a message's time: down while folded, turned up while open.
struct FoldMark: View {
    let isOpen: Bool

    var body: some View {
        Icon(.down, size: 14)
            .foregroundStyle(Color.textFaint)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
    }
}
