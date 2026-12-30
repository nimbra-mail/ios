import SwiftUI

/// An open group: the conversations with one person or service, under their name, each row
/// as in the list it came from. Their older mail loads as the end is reached; it goes back
/// to the list once none is left and nothing more can come.
struct SenderGroupView: View {
    let ref: SenderGroupRef
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.selectThread) private var selectThread
    /// In a stack of `MailboxPage`s, whose threads go on its path.
    var usesMailboxPath = false
    /// The Inbox's header row, where there is one: Back and the title show in it, not in
    /// the bar.
    @Environment(InboxHeader.self) private var header: InboxHeader?
    @State private var openRow: String?
    @State private var snoozing: MailThread.ID?
    @State private var labelling: LabelRequest?
    @State private var deleting: MailThread.ID?
    @State private var sorting: MailThread.ID?
    /// Members were read: an empty list from then on means all of them left.
    @State private var hasListed = false
    @State private var endShows = false

    var body: some View {
        let listed = app.members(of: ref.sender, in: ref.key, previous: app.groupRows[ref] ?? [])
        let more = app.hasOlderMail(ref)
        let name = app.groupPerson(ref.sender, in: listed).name
        let count = listed.count.formatted() + (more ? "+" : "")
        let title = "\(name)  \(count)"
        let spoken = more ? String(localized: "\(name), \(listed.count) or more") : "\(name), \(count)"
        if header != nil {
            // While selecting, the list's header row shows the selection's instead.
            page(listed).inboxHeader(.senderGroup(title, spoken: spoken))
        } else {
            page(listed)
                .navigationTitle(Text(verbatim: title))
                .navigationBarTitleDisplayMode(.inline)
                // MARK: Selection: Cancel takes Back's place.
                .navigationBarBackButtonHidden(isSelecting)
                .toolbar { bar(title: title, spoken: spoken) }
        }
    }

    private var isSelecting: Bool { app.selection?.sender == ref.sender }

    @ToolbarContentBuilder
    private func bar(title: String, spoken: String) -> some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation(.smooth(duration: 0.25)) { app.endSelecting() }
                } label: {
                    Label { Text("Cancel") } icon: { Icon(.x) }
                }
            }
            ToolbarItem(placement: .principal) {
                SelectionTitle()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(app.isAllSelected ? "Deselect all" : "Select all") {
                    if app.isAllSelected { app.deselectAll() } else { Task { await app.selectAll() } }
                }
            }
        } else {
            ToolbarItem(placement: .principal) {
                Text(verbatim: title)
                    .nimbraText(.subheadMedium)
                    .accessibilityLabel(Text(verbatim: spoken))
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private func page(_ listed: [MailThread]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(listed) { thread in
                    MailboxThreadLink(
                        thread: thread, mailbox: ref.key.mailbox, labelling: $labelling, deleting: $deleting,
                        sorting: $sorting, openRow: $openRow, snoozing: $snoozing, listKey: ref.key,
                        usesMailboxPath: usesMailboxPath, groupSender: ref.sender
                    )
                    .transition(.opacity)
                }
                end
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.25), value: listed.map(\.id))
            .environment(\.listsEveryAccount, ref.key.isEveryAccount)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.bgList.ignoresSafeArea() }
        // A scroll at the end asks again what rested.
        .onScrollPhaseChange { _, phase in
            if phase == .interacting, endShows { app.wakeOlderMail(ref) }
        }
        .snoozesThread($snoozing, app: app)
        .sheet(item: $labelling) { LabelsSheet(request: $0) }
        .deletesForever($deleting)
        .sortsSender($sorting)
        .selectsThreads(in: ref.key, sitsOnTabBar: selectThread == nil)
        .onAppear { app.openSenderGroup(ref) }
        .onChange(of: listed, initial: true) { _, listed in
            // Refused, a deletion gives them back: the page stays theirs until then.
            if !listed.isEmpty || app.deletingForever == 0 { app.groupRows[ref] = listed }
            if !listed.isEmpty { hasListed = true }
            leaveWhenEmpty(listed)
        }
        .onChange(of: isStalled) { leaveWhenEmpty(listed) }
        // Not while a deletion may still ask for Google's full access, over this page.
        .onChange(of: app.deletingForever) { leaveWhenEmpty(listed) }
        .onChange(of: app.preferences.groupBySender) { _, on in
            if !on { dismiss() }
        }
        // Another Space or account shown: the list under it is no longer the group's.
        .onChange(of: app.inboxKey) { before, _ in
            if before == ref.key { dismiss() }
        }
        // Emptied while a thread was open over it.
        .onAppear { leaveWhenEmpty(listed) }
    }

    /// Where the older mail comes: its spinner, or why it does not.
    @ViewBuilder private var end: some View {
        if app.hasOlderMail(ref) {
            let search = app.groupSearches[ref]
            Group {
                if search?.isOffline == true {
                    Text("You’re offline")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                } else if search?.next != nil || search == nil {
                    ProgressView()
                } else {
                    // Resting: the row stays, for a scroll to wake it.
                    Color.clear.frame(height: 20)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .onAppear {
                endShows = true
                app.wakeOlderMail(ref)
            }
            .onDisappear { endShows = false }
            .task(id: search?.step ?? 0) {
                app.openSenderGroup(ref)
                await app.loadOlderMail(ref)
            }
        }
    }

    /// Offline, or every account resting: nothing more is coming by itself.
    private var isStalled: Bool {
        guard let search = app.groupSearches[ref] else { return false }
        return !search.isLoading && search.next == nil
    }

    private func leaveWhenEmpty(_ listed: [MailThread]) {
        guard app.deletingForever == 0 else { return }
        if hasListed, listed.isEmpty, !app.hasOlderMail(ref) || isStalled { dismiss() }
    }
}
