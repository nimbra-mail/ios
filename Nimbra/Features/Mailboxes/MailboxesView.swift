import NimbraCore
import SwiftUI

/// 06 · Mailboxes: All inboxes and the accounts, then the selected account's Split Inbox,
/// mailboxes and labels, in the engine's order as the Mac's sidebar lists them; with All
/// inboxes selected, every account's mailboxes. Each opens its list. Edit puts the accounts
/// in order (06 · Mailboxes · Edit accounts).
struct MailboxesView: View {
    @Environment(AppModel.self) private var app
    @State private var path = NavigationPath()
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
    #if DEBUG
    /// The demo launch's `-Present blocked-senders`, for screenshots of 12 · Blocked senders
    /// (Settings opens it in the app).
    @State private var showsBlocked = UserDefaults.standard.string(forKey: "Present") == "blocked-senders"
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isEditingAccounts {
                    AccountOrderList()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            accounts
                            if app.showsEveryAccount {
                                everyAccount
                            } else if let account = app.account {
                                sections(of: account)
                            }
                        }
                        // Level with the row's glass above, left and right.
                        .padding(.horizontal, FloatingChrome.margin)
                        .padding(.bottom, 24)
                    }
                    .scrollPosition($scroll)
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                    .pullToRefresh { await refresh(); return nil }
                }
            }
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
            .navigationDestination(for: ListingKey.self) { key in
                MailboxListView(key: key)
            }
            .navigationDestination(for: MailThread.ID.self) { id in
                ThreadView(id: id)
            }
            .task(id: app.accountID) {
                guard let id = app.accountID else { return }
                await app.showMailboxes(id)
            }
            .task(id: app.showsEveryAccount) {
                // Every account's counts and snoozes, for its mailboxes' rows.
                guard app.showsEveryAccount else { return }
                for account in app.accounts where account.id != app.accountID {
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
        // The demo launch's `-Mailbox drafts|trash|spam` (with `-Tab mailboxes`): the work
        // account's Drafts, Trash or Spam, for screenshots; `-DraftEdit draft-launch` then
        // edits that draft and closes it, as a person would.
        .task {
            let demo: [String: Mailbox] = ["drafts": .drafts, "trash": .trash, "spam": .spam]
            guard let mailbox = UserDefaults.standard.string(forKey: "Mailbox").flatMap({ demo[$0] }), path.isEmpty else { return }
            path.append(ListingKey(account: SampleData.work.id, mailbox: mailbox))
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

    // MARK: Accounts

    private var accounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                SectionHeader("ACCOUNTS")
                if app.accounts.count > 1 {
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
                if app.accounts.count > 1 {
                    // Selected, it lists every account's mailboxes here; it opens All inboxes.
                    Button {
                        app.showsEveryAccount = true
                        if let opensMailbox { opensMailbox(.allInboxes) } else { path.append(ListingKey.allInboxes) }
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
                ForEach(app.accounts) { account in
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

    // MARK: Every account

    /// With All inboxes selected: every account's Starred, Important, Snoozed, Reminders,
    /// Drafts, Sent, Spam and Trash, each one list of them all.
    @ViewBuilder
    private var everyAccount: some View {
        SectionHeader("MAILBOX · EVERY ACCOUNT")
        GroupCard {
            ForEach(Array(app.everyAccountMailboxes.enumerated()), id: \.element) { index, mailbox in
                MailboxLink(key: .every(mailbox)) {
                    MailboxRow(
                        icon: mailbox.icon, title: mailbox.title.map { Text($0) } ?? Text(verbatim: ""),
                        count: app.everyCount(mailbox), divider: index > 0
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func refresh() async {
        if app.showsEveryAccount {
            for account in app.accounts { await app.showMailboxes(account.id) }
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
            SectionHeader("SPLIT INBOX · \(name)")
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
                MailboxLink(key: ListingKey(account: account.id, mailbox: .label(id: label.id))) {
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
        MailboxLink(key: ListingKey(account: account.id, mailbox: mailbox)) {
            MailboxRow(
                icon: mailbox.icon, title: mailbox.title.map { Text($0) } ?? Text(verbatim: ""),
                count: app.count(mailbox, in: account.id), divider: divider
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    MailboxesView().environment(AppModel.sample())
}

/// A mailbox's row: opens its list, pushed over Mailboxes, or beside it where something
/// says so (`opensMailbox`).
private struct MailboxLink<Label: View>: View {
    let key: ListingKey
    @ViewBuilder let label: Label
    @Environment(\.opensMailbox) private var opensMailbox

    var body: some View {
        if let opensMailbox {
            Button { opensMailbox(key) } label: { label }
        } else {
            NavigationLink(value: key) { label }
        }
    }
}

extension EnvironmentValues {
    /// Opens a mailbox's list beside Mailboxes (an iPhone Duo's open screen) instead of
    /// pushing it.
    @Entry var opensMailbox: ((ListingKey) -> Void)? = nil
}
