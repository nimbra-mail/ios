import NimbraCore
import QuickLook
import SwiftUI

/// 03 · Thread: labels, the subject, earlier messages folded, the latest in full (it folds
/// too), and the actions in a floating glass bar. Opening it reads its messages and marks it read as
/// Preferences say; links show their address before they leave the app.
struct ThreadView: View {
    let id: MailThread.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The conversations above and below, to go to (`ThreadReader`).
    @Environment(\.threadSteps) private var steps
    @Environment(\.threadArrival) private var arrival
    @AppStorage(AfterHandling.key) private var afterHandling = AfterHandling.byDefault
    /// The one to open once this one has left its list, as Settings say; nil, the list.
    @State private var following: MailThread.ID?
    /// When it came up, for a second tap meant for the one before it (`handle`).
    @State private var shownAt = ContinuousClock.now
    /// Reached from another conversation, its content has slid into place.
    @State private var hasArrived = false
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The tabs' toast, shown here over the action bar.
    @Environment(\.threadToastHost) private var toastHost
    /// The iPhone's, or a column beside the list (iPad, Duo).
    @Environment(\.threadLayout) private var layout
    @Environment(\.usesDuoSideReaderToolbar) private var usesDuoSideReaderToolbar
    /// Debug builds open Snooze at once, for screenshots: `-Snoozing YES`.
    @State private var isSnoozing = DemoLaunch.bool("Snoozing")
    /// Earlier messages opened in full: the unread ones at first (`Folding.opening`).
    @State private var expanded: Set<Message.ID> = []
    /// The thread whose unread messages `expanded` was opened on, once its messages came.
    @State private var openedOn: MailThread.ID?
    /// The latest message was folded into the card with the others. Debug builds fold it
    /// at launch, for screenshots: `-ThreadState folded`.
    @State private var latestFolded = DemoLaunch.string("ThreadState") == "folded"
    /// A long conversation's hidden middle was shown (`Folding.hidden`).
    @State private var revealedMiddle = false
    /// A tapped web link, waiting for the person to open it.
    @State private var link: LinkConfirmation?
    /// Where the reader was last touched, and where the link's address points: the link
    /// itself, or the middle of the page when it was opened without a touch (VoiceOver).
    @State private var touch = LastTouch()
    @State private var linkPlace: CGPoint?
    @State private var fullLink: LinkConfirmation?
    /// A tapped phone number, waiting for the person to call or write to it.
    @State private var phone: PhoneLink?
    @State private var readerHeight: CGFloat = .infinity
    /// A list's unsubscribe page, waiting for the person to open it.
    @State private var unsubscribePage: URL?
    @State private var previewURL: URL?
    /// The thread was on screen: when it is gone after that, it left the mailbox.
    @State private var wasShown = false
    // MARK: Signing and encrypting
    /// A page of Settings over the thread: a key to compare, or the account's Security.
    @State private var settingsPage: SettingsRoute?
    // MARK: Gatekeeper
    @Environment(\.gatekeeper) private var gatekeeper
    @Environment(\.asksAboutSender) private var asksAboutSender
    /// The sender was answered: the page is leaving, as it was.
    @State private var answered: Person?
    // MARK: Mailboxes
    @State private var labelling: LabelRequest?
    /// Filter messages like this: the new filter being made.
    @State private var filtering: FilterForm?
    @State private var deleting: MailThread.ID?
    /// Whose sender "Always show in…" is about.
    @State private var sorting: MailThread.ID?
    /// The messages the thread sets aside here are shown among the others.
    @State private var showingAside = false
    /// Where the subject ends, in the page's content.
    @State private var subjectBottom: CGFloat = .infinity
    /// The subject has scrolled under the top bar: the bar shows it instead.
    @State private var subjectInBar = false

    var body: some View {
        if layout.hasActionBar {
            compactPage
        } else {
            // A column beside the list (iPad): Star and More on one glass in the column's bar.
            nativeToolbarPage
        }
    }

    @ViewBuilder
    private var compactPage: some View {
        if usesDuoSideReaderToolbar {
            // Individual native items let the Duo arrange Back, the arrows and Star on its side.
            nativeToolbarPage.toolbarRole(.editor)
        } else {
            // From the first frame, so the push finds it: in the Inbox, the row's Back, arrows
            // and Star, morphing from the Inbox's; elsewhere, the system's bar.
            page.floatingChrome(thread: id, title: barTitle) {
                HStack(spacing: 0) {
                    arrow(.previous)
                    arrow(.next)
                }
            } second: {
                if let thread = app.thread(id) { star(thread) }
            }
        }
    }

    private var nativeToolbarPage: some View {
        page
            .toolbar { columnItems }
            .navigationTitle(Text(verbatim: barTitle ?? ""))
            .navigationBarTitleDisplayMode(.inline)
    }

    /// The subject, in the top bar once it has scrolled out of sight under it.
    private var barTitle: String? {
        subjectInBar ? app.thread(id)?.shownSubject : nil
    }

    private var page: some View {
        Group {
            if let thread = app.thread(id) {
                content(showingAside ? thread.withAside : thread)
                    .onAppear { wasShown = true }
            } else {
                // Done, trashed or snoozed from here: the thread has left the mailbox. (Before
                // it was shown, it is still being listed: a link or a launch can open it first.)
                Color.bgList.onAppear { if wasShown, answered == nil { leave() } }
            }
        }
    }

    @ToolbarContentBuilder
    private var columnItems: some ToolbarContent {
        if let thread = app.thread(id) {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if layout.hasActionBar {
                    stepButton(.previous) { Label { Text("Previous thread") } icon: { Icon(.up) } }
                    stepButton(.next) { Label { Text("Next thread") } icon: { Icon(.down) } }
                }
                Button {
                    Task { await app.toggleStar(id) }
                } label: {
                    Label { Text(thread.isStarred ? "Unstar" : "Star") } icon: {
                        Icon(.star).foregroundStyle(thread.isStarred ? Color.accentAmber : Color.textPrimary)
                    }
                }
                // The bar draws its items in their tint, not the icon's own colour.
                .tint(thread.isStarred ? Color.accentAmber : Color.textPrimary)
                .accessibilityAddTraits(thread.isStarred ? .isSelected : [])
                // The action bar has it, where there is one.
                if !layout.hasActionBar {
                    Menu {
                        more(thread)
                    } label: {
                        Label { Text("More") } icon: { Icon(.more) }
                    }
                }
            }
        }
    }

    private func content(_ thread: MailThread) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let person = askedAbout {
                    GatekeeperAsk(name: person.nameOrAddress) { accept in answerSender(person, accept: accept) }
                        // A little past the text's margin on both sides.
                        .padding(.horizontal, -4)
                }
                if !thread.labels.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(thread.labels, id: \.self) { label in
                            LabelPill(name: label, dot: Color(engineHex: app.labelColor(named: label, in: thread.id.account)) ?? .accent)
                        }
                    }
                }
                SubjectTitle(subject: thread.shownSubject)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.content)).maxY } action: {
                        subjectBottom = $0
                    }
                Participants(
                    people: thread.participants, messageCount: max(thread.messageCount, thread.messages.count),
                    authenticity: thread.senderAuthenticity(of:), ownCopy: thread.wroteOwnCopy
                )
                asideLine(app.thread(id) ?? thread)
                messages(thread)
            }
            .frame(maxWidth: layout.maxWidth ?? .infinity, alignment: .leading)
            .padding(.horizontal, layout.margin)
            .frame(maxWidth: .infinity)
            .padding(.top, layout.top)
            .padding(.bottom, 24)
            .modifier(Arrival(from: arrival, hasArrived: hasArrived, reduceMotion: reduceMotion))
            .onAppear { withAnimation(.smooth(duration: 0.25)) { hasArrived = true } }
            // Links in the reader come here before opening outside the app.
            .environment(\.openURL, OpenURLAction { url in
                follow(url, in: thread)
                return .handled
            })
            .coordinateSpace(.named(Self.content))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { readerHeight = $0 }
        .gesture(ReaderTouch { [touch] in touch.point = $0 })
        // Behind the page, so it covers nothing for a touch or VoiceOver.
        .background { linkAddress }
        // Scrolled past the subject's last line: it is under the top bar.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > subjectBottom
        } action: { _, past in
            // The row animates the title itself (`InboxHeaderRow`).
            subjectInBar = past
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        // With the subject in the top bar, the page goes under a firmer blur, so the
        // subject reads over any mail (a big heading in a newsletter); soft otherwise.
        .scrollEdgeEffectStyle(subjectInBar ? .hard : .soft, for: .top)
        .background(Color.bgList)
        // Where the tab bar was (it slides away): the page's own glass, coming in with it.
        // (Not in the iPad's thread column: its bar has the actions.)
        .safeAreaBar(edge: .bottom) {
            if layout.hasActionBar {
                // The tabs' toast (Undo) over the bar rather than on it (`ThreadToastHost`).
                VStack(spacing: 8) {
                    if toastHost != nil, !app.windowToasts.isEmpty {
                        ToastStack(bottomGap: 0)
                    }
                    ThreadActionBar(
                        done: { handle { await app.markDoneFromThread(id) != nil } },
                        snooze: { isSnoozing = true },
                        trashTitle: app.outsideInbox(id) == .trash ? "Delete forever" : "Move to trash",
                        trash: {
                            if app.outsideInbox(id) == .trash {
                                // For good, so it asks first.
                                following = nextToOpen
                                deleting = id
                            } else {
                                handle { await app.trash(id) != nil }
                            }
                        },
                        reply: { answer(.reply) },
                        replyChoices: app.replyChoices(id),
                        replyAll: { answer(.replyAll) },
                        showsNames: true
                    ) {
                        more(thread)
                    }
                }
                .animation(.smooth(duration: 0.25), value: app.windowToasts)
                .onAppear { toastHost?.show(by: id) }
                .onDisappear { toastHost?.leave(by: id) }
            }
        }
        .sheet(isPresented: $isSnoozing) {
            SnoozeSheet(subject: thread.shownSubject) { date, onlyIfNoReply in
                handle { await app.snooze(id, until: date, onlyIfNoReply: onlyIfNoReply) != nil }
            }
        }
        .sheet(item: $fullLink) { confirmation in
            FullLinkSheet(url: confirmation.url) { openURL(confirmation.url) }
        }
        .confirmationDialog("Unsubscribe", isPresented: isPresent($unsubscribePage), titleVisibility: .visible, presenting: unsubscribePage) { url in
            Button("Open \(url.shownHost)") { openURL(url) }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text("Opens \(url.shownHost) in your browser to unsubscribe.")
        }
        // MARK: Signing and encrypting
        .sheet(isPresented: isPresent($settingsPage), onDismiss: readAgain) {
            if let settingsPage { SettingsPageSheet(route: settingsPage) }
        }
        .task(id: holdsKeyFile) {
            // Add key is offered to an account with a key of its own.
            if holdsKeyFile { await app.loadKeys(id.account) }
        }
        // MARK: Mailboxes
        .sheet(item: $labelling) { LabelsSheet(request: $0) }
        .sheet(item: $filtering) { FilterSheet(form: $0) }
        .deletesForever($deleting)
        .sortsSender($sorting)
        .quickLookPreview($previewURL)
        // Closed, or another file shown: the one before it goes.
        .onChange(of: previewURL) { before, _ in
            if let before { AttachmentFiles.remove(before) }
        }
        .task(id: id) { await app.open(id) }
        .onDisappear { AttachmentFiles.remove(for: id) }
    }

    /// The tapped link's address, on the link: the system points the dialog at the view it is
    /// attached to, so it has one of its own. As tall as a line and as wide as the page
    /// allows around the touch, it leaves no room beside it, where the dialog would cover
    /// the link: only above or below.
    private var linkAddress: some View {
        GeometryReader { page in
            let width = page.size.width
            let place = linkPlace ?? CGPoint(x: width / 2, y: page.size.height / 2)
            // Not nearer to an edge than this: the other side would have room for the dialog.
            let edge = min(100, width / 2)
            let x = min(max(place.x, edge), width - edge)
            Color.clear
                .frame(width: 2 * min(x, width - x), height: 28)
                .confirmationDialog(Text(verbatim: link?.title ?? ""), isPresented: isPresent($link), titleVisibility: .visible, presenting: link) { confirmation in
                    Button("Open Link") { openURL(confirmation.url) }
                    Button("Copy Link") { UIPasteboard.general.url = confirmation.url }
                    if confirmation.isShortened {
                        Button("Full Link") { fullLink = confirmation }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { confirmation in
                    Text(verbatim: confirmation.preview)
                }
                // The number is in the button: a title would say it twice.
                .confirmationDialog(Text(verbatim: phone?.number ?? ""), isPresented: isPresent($phone), titleVisibility: .hidden, presenting: phone) { phone in
                    switch phone.action {
                    case .call: Button("Call \(phone.number)") { openURL(phone.url) }
                    case .message: Button("Message \(phone.number)") { openURL(phone.url) }
                    }
                    Button("Copy Number") { UIPasteboard.general.string = phone.number }
                    Button("Cancel", role: .cancel) {}
                }
                .position(x: x, y: place.y)
        }
    }

    // MARK: Gatekeeper

    /// Who the question above the mail is about: opened from Gatekeeper, its sender still waits
    /// for an answer (or was answered just now, until the page has left).
    private var askedAbout: Person? {
        if let answered { return answered }
        guard asksAboutSender else { return nil }
        return app.waitingMail.first { $0.id == id }?.sender
    }

    /// The ⋯ menu's Block sender, while the question is above the mail: the same answer.
    private var blockAsked: (() -> Void)? {
        guard let person = askedAbout else { return nil }
        return { answerSender(person, accept: false) }
    }

    /// Accept or Block from the open mail: back to the list, or to the inbox after the last one.
    private func answerSender(_ person: Person, accept: Bool) {
        guard answered == nil else { return }
        answered = person
        gatekeeper?.answer(id, accept, app)
    }

    /// Whether any of its messages has an OpenPGP key attached.
    private var holdsKeyFile: Bool {
        let messages = app.thread(id)?.messages ?? []
        return messages.contains { $0.attachments.contains { isOpenpgpKeyFile(mime: $0.mime) } }
    }

    /// Back from a page of Settings: a key imported there may open a message that was locked.
    private func readAgain() {
        guard app.thread(id)?.messages.contains(where: \.isLocked) == true else { return }
        Task { await app.loadMessages(id) }
    }

    /// What the thread sets aside here, in a line with Show (or Hide), as Gmail does: "1
    /// deleted message", "2 messages in Spam", or in Trash "1 message not in Trash".
    @ViewBuilder
    private func asideLine(_ thread: MailThread) -> some View {
        let count = thread.aside.count
        if count > 0 {
            HStack(spacing: 12) {
                Icon(app.bin(openedIn: id) == nil ? .trash : .inbox)
                    .foregroundStyle(Color.textSecondary)
                Text(verbatim: Self.asideText(thread.aside, openIn: app.bin(openedIn: id)))
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(showingAside ? "Hide" : "Show") {
                    withAnimation(.smooth(duration: 0.3)) { showingAside.toggle() }
                }
                .buttonStyle(.bordered)
                .tint(Color.accent)
            }
        }
    }

    /// The line's words for the messages set aside, where the thread is open (`bin`).
    static func asideText(_ aside: [Message], openIn bin: MessageBin?) -> String {
        let count = aside.count
        switch bin {
        case .trash: return String(localized: "\(count) messages not in Trash")
        case .spam: return String(localized: "\(count) messages not in Spam")
        case nil:
            if aside.allSatisfy({ $0.bin == .trash }) { return String(localized: "\(count) deleted messages") }
            if aside.allSatisfy({ $0.bin == .spam }) { return String(localized: "\(count) messages in Spam") }
            return String(localized: "\(count) messages in Trash or Spam")
        }
    }

    /// The most messages a conversation lays out while folded (each mail view is a web view).
    private static let preloadedMessages = 8

    /// The page's content, where the subject's place is measured.
    private static let content = "ThreadContent"

    // MARK: Messages

    @ViewBuilder
    private func messages(_ thread: MailThread) -> some View {
        if thread.latest != nil {
            let open = Folding.open(thread.messages, expanded: expanded, latestFolded: latestFolded)
            let hidden = thread.messages[Folding.hidden(thread.messages, open: open, revealed: revealedMiddle)]
            let shown = Folding.ordered(thread.messages, newestFirst: app.preferences.newestFirst)
            conversation(Self.entries(shown, hidden: hidden), open: open, in: thread)
                // Opens on what is new, once: reading it does not fold it again.
                .onAppear {
                    guard openedOn != id else { return }
                    openedOn = id
                    expanded.formUnion(Folding.opening(thread.messages))
                }
        } else if app.unreadable.contains(id) {
            VStack(alignment: .leading, spacing: 12) {
                Text("This message could not be loaded.")
                    .nimbraText(.reading)
                    .foregroundStyle(Color.textSecondary)
                if let reason = app.unreadableReasons[id] {
                    // The engine's words, made to be shown: what to do about it.
                    Text(verbatim: reason)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .textSelection(.enabled)
                }
                Button("Try again") { Task { await app.loadMessages(id) } }
                    .buttonStyle(.bordered)
                    .tint(Color.accent)
            }
        } else {
            // The messages are coming: a few lines in their place.
            LoadingLines()
        }
    }

    /// A place in the conversation: a message, or the line its hidden middle folds into.
    private enum Entry: Identifiable {
        case message(Message)
        case hidden(ArraySlice<Message>)

        var id: String {
            switch self {
            case .message(let message): message.id
            case .hidden: "hidden"
            }
        }
    }

    /// The messages as shown, the hidden ones as one line where the first of them would be.
    private static func entries(_ shown: [Message], hidden: ArraySlice<Message>) -> [Entry] {
        let ids = Set(hidden.map(\.id))
        var entries: [Entry] = []
        for message in shown {
            if !ids.contains(message.id) {
                entries.append(.message(message))
            } else if !entries.contains(where: { if case .hidden = $0 { true } else { false } }) {
                entries.append(.hidden(hidden))
            }
        }
        return entries
    }

    /// The iPhone's: each message one view, folded to a line or open, so opening one
    /// unrolls its body under its own line rather than swapping a line for a page. Lines
    /// next to each other sit together between hairlines; an open message keeps its space.
    /// A long conversation's middle is one line until it is tapped (`HiddenMessages`).
    private func conversation(_ entries: [Entry], open: Set<Message.ID>, in thread: MailThread) -> some View {
        let isOpen = { (entry: Entry) in open.contains(entry.id) }
        return VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let entryOpen = isOpen(entry)
                let afterOpen = index > 0 && isOpen(entries[index - 1])
                let beforeLine = index + 1 < entries.count && !isOpen(entries[index + 1])
                Group {
                    switch entry {
                    case .message(let message):
                        MessageView(
                            message: message, thread: id,
                            open: { follow($0, in: app.thread(id)) },
                            preview: { previewURL = $0 },
                            settings: { settingsPage = $0 },
                            isOpen: entryOpen,
                            toggle: toggle(message, open: !entryOpen, in: thread),
                            // A short conversation's folded messages are laid out ahead, so
                            // they open at once; a long one's as they are opened.
                            preloads: thread.messages.count <= Self.preloadedMessages
                        )
                    case .hidden(let messages):
                        HiddenMessages(messages: messages) {
                            withAnimation(.smooth(duration: 0.35)) { revealedMiddle = true }
                        }
                    }
                }
                .overlay(alignment: .top) { hairline.opacity(entryOpen ? 0 : 1) }
                // The line after the last of a run closes it.
                .overlay(alignment: .bottom) { hairline.opacity(entryOpen || beforeLine ? 0 : 1) }
                .padding(.top, index > 0 && (entryOpen || afterOpen) ? 18 : 0)
                // The body unrolls inside the message's own frame, not over the next one;
                // the mail view's edge-to-edge width stays.
                .clipShape(HorizontalBleed(horizontal: layout.margin))
            }
        }
    }

    private var hairline: some View {
        Rectangle().fill(Color.borderSubtle).frame(height: 1)
    }

    /// Opens or folds `message`; nil for a message alone, which does not fold.
    private func toggle(_ message: Message, open: Bool, in thread: MailThread) -> (() -> Void)? {
        guard Folding.folds(thread.messages) else { return nil }
        return { setOpen(message, open, in: thread) }
    }

    /// Opens a folded message in full, or folds an open one.
    private func setOpen(_ message: Message, _ open: Bool, in thread: MailThread) {
        withAnimation(.smooth(duration: 0.35)) {
            if message.id == thread.latest?.id {
                latestFolded = !open
            } else if open {
                expanded.insert(message.id)
            } else {
                expanded.remove(message.id)
            }
        }
    }

    // MARK: Top bar

    /// Star, on the glass the Inbox's More had.
    private func star(_ thread: MailThread) -> some View {
        Button {
            Task { await app.toggleStar(id) }
        } label: {
            ChromeIcon(icon: .star, color: thread.isStarred ? Color.accentAmber : Color.textPrimary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(thread.isStarred ? "Unstar" : "Star"))
        .accessibilityAddTraits(thread.isStarred ? .isSelected : [])
    }

    /// One of the two arrows, on the glass the Inbox's Search had.
    private func arrow(_ direction: ThreadSteps.Direction) -> some View {
        stepButton(direction) {
            ChromeIcon(icon: direction == .previous ? .up : .down, width: FloatingChrome.pairWidth / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(direction == .previous ? "Previous thread" : "Next thread"))
    }

    private func stepButton(_ direction: ThreadSteps.Direction, @ViewBuilder label: () -> some View) -> some View {
        let target = direction == .previous ? steps?.previous : steps?.next
        return Button {
            if let target { steps?.go(target, direction) }
        } label: {
            label().opacity(target == nil ? 0.3 : 1)
        }
        .disabled(target == nil)
    }

    @ViewBuilder
    private func more(_ thread: MailThread) -> some View {
        // Until the latest message is read: then Reply offers it when it reaches anyone else
        // (the column's bar, ThreadColumn).
        if app.replyAllReachesOthers(id) == nil {
            Button { answer(.replyAll) } label: {
                Label { Text("Reply all") } icon: { Icon(.replyAll) }
            }
        }
        if layout.hasActionBar {
            Button { answer(.forward) } label: {
                Label { Text("Forward") } icon: { Icon(.forward) }
            }
        }
        // The latest message as it arrived, an .eml.
        Button { answer(.forwardAsAttachment) } label: {
            Label { Text("Forward as attachment") } icon: { Icon(.clip) }
        }
        Button { Task { await app.keepUnread(id) } } label: {
            Label { Text("Mark as unread") } icon: { Icon(.mail) }
        }
        // MARK: Mailboxes · Label, Move to, Star, Block sender
        ThreadMailboxMenu(id: id, labelling: $labelling, filtering: $filtering, blockAsked: blockAsked, hasStar: !layout.hasActionBar)
        if app.sortsSender(id) {
            Button { sorting = id } label: {
                Label { Text("Always show in…") } icon: { Icon(.inbox) }
            }
        }
        if let latest = thread.latest, latest.html != nil {
            Button { app.switchView(latest) } label: {
                if app.showsOriginal(latest) {
                    Label { Text("Switch to reader view") } icon: { Icon(.list) }
                } else {
                    Label { Text("Switch to original") } icon: { Icon(.news) }
                }
            }
        }
        if let link = thread.messages.last(where: { $0.unsubscribe != nil })?.unsubscribe {
            Button { unsubscribe(link, in: thread) } label: {
                Label { Text("Unsubscribe") } icon: { Icon(.ban) }
            }
        }
        RelatedMailItems(id: id, only: [.subject])
        Divider()
        if app.outsideInbox(id) != nil {
            Button { Task { await app.moveToInbox(id) } } label: {
                Label { Text("Move to Inbox") } icon: { Icon(.inbox) }
            }
        }
        Button { Task { await app.copyMessageLink(to: id) } } label: {
            Label { Text("Copy Nimbra link") } icon: { Icon(.link) }
        }
        if let gmail = app.gmailURL(for: id) {
            Button { openURL(gmail) } label: {
                Label { Text("Open in Gmail") } icon: { Icon(.link) }
            }
        }
        if layout.hasActionBar {
            // Trash is in the bar.
            EmptyView()
        } else if app.outsideInbox(id) == .trash {
            Button(role: .destructive) { deleting = id } label: {
                Label { Text("Delete forever") } icon: { Icon(.trash) }
            }
        } else {
            Button(role: .destructive) { Task { await app.trash(id) } } label: {
                Label { Text("Move to trash") } icon: { Icon(.trash) }
            }
        }
        if app.canReportSpam(id) {
            Button(role: .destructive) { handle { await app.reportSpam(id) != nil } } label: {
                Label { Text("Report spam") } icon: { Icon(.ban) }
            }
        }
    }

    // MARK: Leaving the thread

    /// What opens after this one is handled; nil goes back to the list.
    private var nextToOpen: MailThread.ID? {
        afterHandling == .next ? steps?.following : nil
    }

    /// Done, Snooze, Move to trash or Report spam, then the next conversation when Settings
    /// say so. A thread kept by its list (Done, from a label) is handled all the same.
    /// `work` says whether it was made: refused, it does not go on by itself.
    private func handle(_ work: @escaping () async -> Bool) {
        // The second tap of a double tap on the one before, whose place this one just took.
        guard ContinuousClock.now - shownAt > .milliseconds(400) else { return }
        // Before the action takes this one out of the list.
        following = nextToOpen
        Task {
            guard await work() else {
                following = nil
                return
            }
            if following != nil { leave() }
        }
    }

    /// The thread has left: the one that follows, else the list.
    private func leave() {
        if let following, let steps {
            steps.go(following, .next)
        } else {
            dismiss()
        }
    }

    /// A web link shows its address first, and a phone link its number; a mail link opens a
    /// new message; a link to an email opens it here in Nimbra.
    private func follow(_ url: URL, in thread: MailThread?) {
        if AppModel.isMessageLink(url) {
            app.openMessageLink(url)
            return
        }
        guard MailNavigation.leavesApp(url) else { return }
        if url.scheme?.lowercased() == "mailto" {
            _ = app.openMailto(url)
        } else if let number = PhoneLink(url) {
            linkPlace = touch.point
            phone = number
            touch.point = nil
        } else {
            let confirmation = LinkConfirmation(
                url: url, accessibility: dynamicTypeSize.isAccessibilitySize, availableHeight: readerHeight
            )
            if confirmation.opensFullLinkDirectly {
                fullLink = confirmation
            } else {
                linkPlace = touch.point
                link = confirmation
            }
            touch.point = nil
        }
    }

    /// The list's page opens in the browser after the person confirms (the page asks
    /// again); a mail one prepares the exact message the list asks for.
    private func unsubscribe(_ link: String, in thread: MailThread) {
        switch unsubscribeAction(link: link) {
        case .web(let address):
            if let url = URL(string: address), MailNavigation.leavesApp(url) { unsubscribePage = url }
        case .mail(let to, let subject, let body):
            // Sent exactly as the list asks, from the thread's account, without a signature.
            Task { await app.startUnsubscribe(to: to, subject: subject, body: body, account: id.account) }
        case nil:
            app.alert = .invalid(String(localized: "This list’s unsubscribe address is not valid."))
        }
    }

    private func answer(_ answer: Answer) {
        Task { await app.startAnswer(answer, to: id) }
    }

    /// Presented while `value` is set; dismissing clears it.
    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

/// Kept out of the view's state: a touch redraws nothing.
private final class LastTouch {
    var point: CGPoint?
}

/// A conversation reached from the one above or below comes in from that side; it only fades
/// in with Reduce Motion.
private struct Arrival: ViewModifier {
    let from: ThreadSteps.Direction?
    let hasArrived: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        let isComing = from != nil && !hasArrived
        content
            .opacity(isComing ? 0 : 1)
            .offset(y: isComing && !reduceMotion ? (from == .next ? 48 : -48) : 0)
    }
}
