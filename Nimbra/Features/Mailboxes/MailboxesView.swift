import NimbraCore
import SwiftUI

/// 06 · Mailboxes: All inboxes and the accounts, then the selected account's Split Inbox,
/// mailboxes and labels, in the engine's order as the Mac's sidebar lists them; with All
/// inboxes selected, every account's mailboxes. Each opens its list. Edit puts the accounts
/// in order (06 · Mailboxes · Edit accounts).
struct MailboxesView: View {
    @Environment(AppModel.self) private var app
    @Binding var path: [MailboxNavigation.MailboxPage]
    /// The Mailboxes tab tapped while open: back to this list, or up to its top.
    @Environment(\.tabReselections) private var reselections
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var labelEdit: LabelEdit?
    /// The labels folded, the labels inside them hidden (`LabelFolds`).
    @AppStorage(LabelFolds.key) private var folds = ""
    /// Beside this list (an iPhone Duo's open screen), a mailbox opens there.
    @Environment(\.opensMailbox) private var opensMailbox
    /// Debug builds open it at launch, for screenshots: `-EditAccounts YES`.
    @State private var isEditingAccounts = DemoLaunch.bool("EditAccounts")
    /// The Space switcher's pages slide sideways unless Reduce Motion is on.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Which way the last swipe went, for the page's slide.
    @State private var swipedForward = true
    #if DEBUG
    /// The demo launch's `-Present blocked-senders`, for screenshots of 12 · Blocked senders
    /// (Settings opens it in the app).
    @State private var showsBlocked = UserDefaults.standard.string(forKey: "Present") == "blocked-senders"
    #endif

    /// The inbox opened from here, which Gatekeeper is over.
    private var gatekeeperKey: ListingKey? {
        guard case .mailbox(let key) = path.first else { return nil }
        return key
    }

    private var gatekeeper: GatekeeperPlace {
        let under = path.prefix { $0 != .gatekeeper }.filter { if case .thread = $0 { false } else { true } }
        return GatekeeperPlace(
            key: gatekeeperKey, open: { path = under + [.gatekeeper] }, leaveThread: { path = under + [.gatekeeper] }, close: { path = under }
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isEditingAccounts {
                    AccountOrderList()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            // MARK: Spaces: a Space with no account offers to add or move one.
                            if app.isInEmptySpace, let space = app.shownSpace {
                                EmptySpaceView(space: space)
                                templates
                            } else {
                                accounts
                                templates
                                if app.showsEveryAccount {
                                    everyAccount
                                } else if let account = app.account {
                                    sections(of: account)
                                }
                            }
                        }
                        // Level with the row's glass above, left and right.
                        .padding(.horizontal, FloatingChrome.margin)
                        .padding(.bottom, 24)
                        // Another Space's page slides in from the side it was swiped to.
                        .id(app.activeSpace)
                        .transition(spaceTransition)
                    }
                    .scrollPosition($scroll)
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                    .pullToRefresh { await refresh(); return nil }
                    // The page's slide (a fade with Reduce Motion) when another Space shows.
                    .animation(.smooth(duration: 0.3), value: app.activeSpace)
                    // MARK: Spaces: a sideways swipe steps. The phone switches in its bar
                    // (`PhoneTabBarView`); beside a list (the Duo's open screen, which has the
                    // system's bar), the switcher sits above the tabs.
                    .stepsSpaces { swipedForward = $0 > 0 }
                    .safeAreaInset(edge: .bottom) {
                        if opensMailbox != nil {
                            SpaceSwitcher()
                                .padding(.leading, FloatingChrome.margin)
                                .padding(.trailing, FloatingChrome.margin + Self.composeRoom)
                                .padding(.bottom, 12)
                        }
                    }
                }
            }
            .clearsTabBar()
            .background(Color.bgList)
            .onChange(of: reselections) {
                if !path.isEmpty {
                    path.removeLast(path.count)
                } else {
                    withAnimation(.smooth) { scroll.scrollTo(edge: .top) }
                }
            }
            .navigationTitle("Mailboxes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The row over the stack has the bar's items (`header`); the bar keeps none
                // of its own, so its title never shows under the row.
                ToolbarItem(placement: .principal) {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                Group {
                    switch page {
                    case .mailbox(let key): MailboxListView(key: key, usesMailboxPath: true)
                    case .scheduled(let list): ScheduledView(list: list)
                    case .thread(let id):
                        let asks = path.contains(.gatekeeper)
                        ThreadReader(id: id, source: asks ? nil : path.firstMailbox.map { .list(.listing($0)) })
                            .environment(\.asksAboutSender, asks)
                    case .gatekeeper: GatekeeperView(key: gatekeeperKey).environment(\.pushesMailboxPages, true)
                    case .templates: TemplatesView()
                    case .senderGroup(let ref): SenderGroupView(ref: ref, usesMailboxPath: true)
                    }
                }
                .environment(\.gatekeeper, gatekeeper)
            }
            .task { await app.loadTemplates() }
            .task(id: app.accountID) {
                guard let id = app.accountID else { return }
                await app.showMailboxes(id)
            }
            .task(id: app.showsEveryAccount) {
                // Every account's counts and snoozes, for its mailboxes' rows.
                guard app.showsEveryAccount else { return }
                for account in app.spaceAccounts where account.id != app.accountID {
                    await app.showMailboxes(account.id)
                }
            }
            .labelEditing($labelEdit)
            #if DEBUG
            // `-LabelEdit edit:<name>` or `new:<parent>`: the label sheet at launch, for
            // screenshots of 15 · Labels · Edit label and New label inside.
            // `-MailboxesAt bottom` starts at the list's end, for screenshots of the labels.
            .task {
                for _ in 0..<20 where app.account.map({ app.labels($0.id).isEmpty }) ?? true {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                if DemoLaunch.string("MailboxesAt") == "bottom" {
                    try? await Task.sleep(for: .milliseconds(300))
                    scroll.scrollTo(edge: .bottom)
                }
                guard let ask = DemoLaunch.string("LabelEdit"), let account = app.account?.id else { return }
                let parts = ask.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return }
                if parts[0] == "edit", let label = app.labels(account).first(where: { $0.name == parts[1] }) {
                    labelEdit = .rename(label, account: account)
                } else if parts[0] == "new" {
                    labelEdit = .new(account: account, thread: nil, inside: parts[1])
                }
            }
            #endif
        }
        // The bar's items as the Inbox draws its own, over the stack at the very same places
        // (the account, the title, the button on the right), so nothing moves between the
        // tabs. A mailbox pushed over the list has the system's bar.
        .overlay(alignment: .top) {
            if path.isEmpty {
                header
                    .transition(.opacity)
                    // Before the page under it, as the bar's items were.
                    .accessibilitySortPriority(1)
            }
        }
        .animation(.smooth(duration: 0.25), value: path.isEmpty)
        #if DEBUG
        .sheet(isPresented: $showsBlocked) {
            NavigationStack { BlockedSendersView() }
        }
        // The demo launch's `-Mailbox drafts|trash|spam|scheduled` (with `-Tab mailboxes`): the
        // work account's Drafts, Trash, Spam or Scheduled, for screenshots; `-DraftEdit draft-launch` then
        // edits that draft and closes it, as a person would.
        .task {
            if DemoLaunch.string("Mailbox") == "scheduled", path.isEmpty {
                let (account, now) = (SampleData.work.id, Date.now.milliseconds)
                for (draft, hours) in [("draft-launch", Int64(1)), ("draft-audit", 26)] {
                    guard let message = SampleData.draft(draft).map({ app.asSaved($0, account: account) }) else { continue }
                    _ = await app.engine(for: account) {
                        try $0.scheduleSend(accountId: account, message: message, draftId: draft, atMs: now + hours * 3_600_000)
                    }
                }
                await app.loadScheduled(account)
                openPage(.scheduled(ScheduledList(account: account)))
                return
            }
            let demo: [String: Mailbox] = ["drafts": .drafts, "trash": .trash, "spam": .spam]
            guard let mailbox = UserDefaults.standard.string(forKey: "Mailbox").flatMap({ demo[$0] }), path.isEmpty else { return }
            openMailbox(ListingKey(account: SampleData.work.id, mailbox: mailbox))
            guard let thread = UserDefaults.standard.string(forKey: "DraftEdit") else { return }
            try? await Task.sleep(for: .seconds(1))
            await app.openDraft(thread: MailThread.ID(account: SampleData.work.id, thread: thread))
            guard let composer = app.composer else { return }
            try? await Task.sleep(for: .seconds(1))
            // The text part as the editor would have it, before the line typed.
            if composer.text.isEmpty, let start = SampleData.draft(thread) { composer.text = DraftPreview.ownPart(start.body) }
            composer.written += "<div>Sending the final numbers tonight.</div>"
            composer.text += "\nSending the final numbers tonight."
            composer.changed()
            app.close(composer)
        }
        #endif
    }

    // MARK: Spaces

    /// Compose's 62 pt and the room between it and the tabs (Figma: the band is as wide as
    /// the tabs).
    private static let composeRoom: CGFloat = 90

    /// The page of another Space: slid in from the side it came from (a tap on the
    /// switcher, from the right), or faded with Reduce Motion.
    private var spaceTransition: AnyTransition {
        reduceMotion ? .opacity : .push(from: swipedForward ? .trailing : .leading)
    }

    private func openMailbox(_ key: ListingKey) {
        openPage(.mailbox(key))
    }

    private func openPage(_ page: MailboxNavigation.MailboxPage) {
        if let opensMailbox {
            opensMailbox(page)
        } else {
            path.append(page)
        }
    }

    // MARK: Accounts

    private var accounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                if let space = app.shownSpace {
                    SectionHeader("ACCOUNTS · \(space.name.uppercased())")
                } else {
                    SectionHeader("ACCOUNTS")
                }
                if app.allAccounts.count > 1 {
                    Button {
                        withAnimation(.smooth) { isEditingAccounts = true }
                    } label: {
                        Text("Edit")
                            .nimbraText(.subheadMedium)
                            .foregroundStyle(Color.accent)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                    .accessibilityHint(Text("Puts the accounts in order"))
                }
            }
            GroupCard {
                if app.spaceAccounts.count > 1 {
                    // Selected, it lists every account's mailboxes here; it opens All inboxes.
                    Button {
                        app.showsEveryAccount = true
                        openMailbox(.allInboxes)
                    } label: {
                        MailboxRow(
                            icon: .mail, iconColor: .accent, title: Text("All inboxes"), count: app.allInboxesUnread, divider: false,
                            iconSlot: 28
                        )
                            .background {
                                if app.showsEveryAccount { Rectangle().fill(Color.surfaceSelected) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(app.showsEveryAccount ? .isSelected : [])
                }
                ForEach(app.spaceAccounts) { account in
                    AccountRow(
                        account: account, unread: app.inboxUnread(account.id),
                        isSelected: !app.showsEveryAccount && account.id == app.accountID
                    ) {
                        app.showsEveryAccount = false
                        Task { await app.selectAccount(account.id) }
                    }
                }
            }
        }
    }

    /// The account's picture (Add account and Settings), "Mailboxes", and Appearance, or
    /// Done while the accounts are put in order: the Inbox's row's places and glass.
    private var header: some View {
        ZStack {
            HStack(spacing: FloatingChrome.itemGap) {
                InboxToolbar.AccountActions()
                    .chromeGlass()
                Spacer(minLength: 0)
                if isEditingAccounts {
                    Button {
                        withAnimation(.smooth) { isEditingAccounts = false }
                    } label: {
                        Text("Done")
                            .nimbraText(.bodyMedium)
                            .frame(height: FloatingChrome.itemSize - 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.accent)
                } else {
                    AppearanceButton()
                        .chromeGlass()
                }
            }
            NavTitle(title: Text("Mailboxes"))
                .padding(.horizontal, 2 * FloatingChrome.itemSize + FloatingChrome.itemGap + FloatingChrome.titleGap)
        }
        .frame(height: FloatingChrome.itemSize)
        .padding(.horizontal, FloatingChrome.margin)
        .tint(Color.textPrimary)
        .accessibilityElement(children: .contain)
    }

    // MARK: Templates

    /// The mail templates, in a card of their own: every account and Space uses the same.
    private var templates: some View {
        GroupCard {
            Button { openPage(.templates) } label: {
                MailboxRow(icon: .fileText, title: Text("Templates"), count: app.templates.count, divider: false)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    // MARK: Every account

    /// With All inboxes selected: every account's Starred, Important, Snoozed, Reminders,
    /// Drafts, Sent, Spam and Trash, each one list of them all.
    @ViewBuilder
    private var everyAccount: some View {
        if let space = app.shownSpace {
            SectionHeader("MAILBOX · \(space.name.uppercased())")
        } else {
            SectionHeader("MAILBOX · EVERY ACCOUNT")
        }
        GroupCard {
            ForEach(Array(app.everyAccountMailboxes.enumerated()), id: \.element) { index, mailbox in
                Button { openMailbox(.every(mailbox)) } label: {
                    MailboxRow(
                        icon: mailbox.icon, title: mailbox.title.map { Text($0) } ?? Text(verbatim: ""),
                        count: app.everyCount(mailbox), divider: index > 0
                    )
                }
                .buttonStyle(.plain)
                if mailbox == .snoozed { scheduled(.every) }
            }
        }
    }

    /// The Send later messages, after Snoozed, only while something waits.
    @ViewBuilder
    private func scheduled(_ list: ScheduledList) -> some View {
        let count = app.scheduled(in: list).count
        if count > 0 {
            Button { openPage(.scheduled(list)) } label: {
                MailboxRow(icon: .clockArrowUp, title: Text("Scheduled"), count: count)
            }
            .buttonStyle(.plain)
        }
    }

    private func refresh() async {
        if app.showsEveryAccount {
            for account in app.spaceAccounts { await app.showMailboxes(account.id) }
        } else if let id = app.accountID {
            await app.showMailboxes(id)
        }
    }

    // MARK: The selected account

    @ViewBuilder
    private func sections(of account: Account) -> some View {
        let name = account.name.uppercased()
        let split = app.mailboxes(account.id, in: .split)
        if !split.isEmpty {
            SectionHeader("INBOX CATEGORIES · \(name)")
            GroupCard {
                ForEach(Array(split.enumerated()), id: \.element.mailbox) { index, entry in
                    link(entry.mailbox, in: account, divider: index > 0)
                }
            }
        }

        SectionHeader("MAILBOX · \(name)")
        GroupCard {
            ForEach(Array(app.mailboxes(account.id, in: .mailboxes).enumerated()), id: \.element.mailbox) { index, entry in
                link(entry.mailbox, in: account, divider: index > 0)
                if entry.mailbox == .snoozed { scheduled(ScheduledList(account: account.id)) }
            }
        }

        // An IMAP or Microsoft account has folders, as the Mac calls them; Gmail and JMAP labels.
        SectionHeader(account.kind.hasLabels ? "LABELS · \(name)" : "FOLDERS · \(name)")
        let labels = app.labels(account.id)
        let names = Set(labels.map(\.name))
        let shown = LabelTree.nodes(labels).filter { !LabelFolds.isHidden($0, in: account.id, among: names, folds) }
        GroupCard {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, node in
                let label = node.label
                Button { openMailbox(ListingKey(account: account.id, mailbox: .label(id: label.id))) } label: {
                    LabelTreeRow(
                        node: node, count: app.count(.label(id: label.id), in: account.id),
                        isFolded: LabelFolds.isFolded(label.name, in: account.id, folds), divider: index > 0
                    ) {
                        withAnimation(.smooth(duration: 0.25)) {
                            folds = LabelFolds.toggled(label.name, in: account.id, folds)
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu { labelMenu(label, in: account.id) }
            }
            Button {
                labelEdit = .new(account: account.id, thread: nil)
            } label: {
                MailboxRow(
                    icon: .plus, iconColor: .accent,
                    title: account.kind.hasLabels ? Text("New label") : Text("New folder"),
                    titleColor: .accent, divider: !shown.isEmpty
                )
            }
            .buttonStyle(.plain)
        }
        if names.contains(where: { $0.contains("/") }) {
            GroupFootnote(account.kind.hasLabels
                ? Text("The arrow folds the labels inside a label. Touch and hold a label to edit it, nest it, or make one inside it.")
                : Text("The arrow folds the folders inside a folder. Touch and hold a folder to edit it, nest it, or make one inside it."))
        } else if !labels.isEmpty {
            GroupFootnote(account.kind.hasLabels
                ? Text("Touch and hold a label to edit it, nest it, or make one inside it.")
                : Text("Touch and hold a folder to edit it, nest it, or make one inside it."))
        }
        sharedSections(of: account)
    }

    /// Each mailbox shared with the account (Microsoft 365): its folders, the ones with a job
    /// first. They are changed where the mailbox is, so they have no menu.
    @ViewBuilder
    private func sharedSections(of account: Account) -> some View {
        ForEach(app.sharedMailboxes(account.id)) { mailbox in
            // Folds of its own: its folders may be called what the account's are.
            let owner = "\(account.id)/\(mailbox.id)"
            let names = Set(mailbox.folders.map(\.label.name))
            let shown = mailbox.folders.filter { !LabelFolds.isHidden($0, in: owner, among: names, folds) }
            SectionHeader("SHARED · \(mailbox.name.uppercased())")
            GroupCard {
                ForEach(Array(mailbox.places.enumerated()), id: \.element.id) { index, folder in
                    Button { openMailbox(ListingKey(account: account.id, mailbox: .label(id: folder.id))) } label: {
                        MailboxRow(
                            icon: folder.role?.icon ?? .tag, title: Text(verbatim: folder.title),
                            count: app.count(folder, in: account.id), divider: index > 0
                        )
                    }
                    .buttonStyle(.plain)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, node in
                    Button { openMailbox(ListingKey(account: account.id, mailbox: .label(id: node.id))) } label: {
                        LabelTreeRow(
                            node: node, count: app.count(.label(id: node.id), in: account.id),
                            isFolded: LabelFolds.isFolded(node.label.name, in: owner, folds), divider: index > 0 || !mailbox.places.isEmpty
                        ) {
                            withAnimation(.smooth(duration: 0.25)) {
                                folds = LabelFolds.toggled(node.label.name, in: owner, folds)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// A label's menu: Edit…, New label inside… and Delete label… (folder, on IMAP and
    /// Microsoft accounts).
    @ViewBuilder
    private func labelMenu(_ label: MailLabel, in account: Account.ID) -> some View {
        let hasLabels = app.account(account)?.kind.hasLabels ?? true
        Button { labelEdit = .rename(label, account: account) } label: {
            Label { Text("Edit…") } icon: { Icon(.pen) }
        }
        Button { labelEdit = .new(account: account, thread: nil, inside: label.name) } label: {
            Label { hasLabels ? Text("New label inside…") : Text("New folder inside…") } icon: { Icon(.plus) }
        }
        Button(role: .destructive) { labelEdit = .delete(label, account: account) } label: {
            Label { hasLabels ? Text("Delete label…") : Text("Delete folder…") } icon: { Icon(.trash) }
        }
    }

    private func link(_ mailbox: Mailbox, in account: Account, divider: Bool) -> some View {
        let key = ListingKey(account: account.id, mailbox: mailbox)
        return Button { openMailbox(key) } label: {
            MailboxRow(
                icon: mailbox.icon, title: key.mailbox.title.map { Text($0) } ?? Text(verbatim: ""),
                count: app.count(mailbox, in: account.id), divider: divider
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    @Previewable @State var path: [MailboxNavigation.MailboxPage] = []
    MailboxesView(path: $path).environment(AppModel.sample())
}

extension EnvironmentValues {
    /// Opens a mailbox's list, or the Scheduled one, beside Mailboxes (an iPhone Duo's open
    /// screen) instead of pushing it.
    @Entry var opensMailbox: ((MailboxNavigation.MailboxPage) -> Void)? = nil
}
