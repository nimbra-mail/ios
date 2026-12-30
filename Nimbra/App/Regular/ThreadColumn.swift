import SwiftUI

/// The thread column of the iPad's split view (02 · Inbox, 03 · Thread): the thread picked
/// in the list, with the kit's iPad/Toolbar · Thread over it (Done, Snooze, Reply and
/// Forward; Star and More; the previous and next thread). Shown on its own (03 · Thread), it
/// has Back to Inbox and the quick reply at the bottom.
struct ThreadColumn: View {
    let list: ListChoice
    @Binding var selection: MailThread.ID?
    /// Shown on its own, over the whole screen (03 · Thread).
    let isFullScreen: Bool
    /// Whether the sidebar sits beside the list, so the button hiding the columns hides it
    /// too; where it floats (or is hidden), the button hides the list alone.
    let hidesSidebar: Bool
    /// Hides the sidebar and the list, leaving the thread on its own; nil where the bar has
    /// no room for its button (portrait, whose sidebar floats over the columns anyway).
    let hideColumns: (() -> Void)?
    let back: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.usesDuoSideReaderToolbar) private var usesDuoSideReaderToolbar
    /// Debug builds open Snooze at launch, for screenshots: `-Snooze YES` (05 · Snooze).
    @State private var isSnoozing = false

    var body: some View {
        NavigationStack {
            Group {
                if let id = selection {
                    ThreadView(id: id)
                        .id(id)
                        .toolbar { toolbar(id) }
                        .safeAreaBar(edge: .bottom) {
                            if usesDuoSideReaderToolbar {
                                readerFooter(id)
                            } else if isFullScreen {
                                QuickReply(id: id)
                            }
                        }
                } else {
                    // While the list beside it first loads, a thread's shape; else nothing.
                    ZStack {
                        Color.bgList.ignoresSafeArea()
                        if app.isLoading(list), !app.listsAccountsToSignIn(list) {
                            LoadingThread()
                                .transition(.opacity)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
                }
            }
            .animation(.smooth(duration: 0.3), value: selection == nil)
            // The keyboard's Done, Snooze, Trash and the next thread (`MailCommands`); none
            // while Snooze is up.
            .focusedSceneValue(\.threadKeys, isSnoozing ? nil : selection.map(keys))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .environment(\.threadLayout, layout)
        }
        .task {
            guard DemoLaunch.bool("Snooze") else { return }
            try? await Task.sleep(for: .seconds(3))
            isSnoozing = true
        }
    }

    @State private var width: CGFloat = 0

    /// 48 pt either side, 36 in portrait's narrower column; at most 680 (720 over the whole
    /// landscape screen), centred.
    private var layout: ThreadLayout {
        ThreadLayout(
            margin: width < 650 ? 36 : 48,
            maxWidth: width >= 1300 ? 720 : 680,
            top: 34,
            hasActionBar: false
        )
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ id: MailThread.ID) -> some ToolbarContent {
        if isFullScreen {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: back) {
                    Label { Text("Back to Inbox") } icon: { Icon(.back) }
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        } else if let hideColumns {
            // On its own glass before Done: the sidebar and the list go, the thread stays.
            ToolbarItem(placement: .topBarLeading) {
                Button(action: hideColumns) {
                    Label { Text(hidesSidebar ? "Hide sidebar and list" : "Hide list") } icon: { Icon(.sidebar) }
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
        }
        if !usesDuoSideReaderToolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                action("Done", .done) { leave(id) { await app.markDoneFromThread(id) } }
                action("Snooze", .clock) { isSnoozing = true }
                    .popover(isPresented: $isSnoozing, arrowEdge: .top) { snoozeSheet(id) }
                action("Reply", .reply) { Task { await app.startAnswer(.reply, to: id) } }
                // Only once the latest message shows there is someone else to answer; More
                // has it otherwise (ThreadView).
                if app.replyAllReachesOthers(id) == true {
                    action("Reply all", .replyAll) { Task { await app.startAnswer(.replyAll, to: id) } }
                }
                action("Forward", .forward) { Task { await app.startAnswer(.forward, to: id) } }
            }
        }
        // ThreadView's Star and More come here, then the previous and next thread.
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            let neighbours = neighbours(of: id)
            Button { selection = neighbours.previous } label: {
                Label { Text("Previous thread") } icon: { Icon(.up) }
            }
            .disabled(neighbours.previous == nil)
            Button { selection = neighbours.next } label: {
                Label { Text("Next thread") } icon: { Icon(.down) }
            }
            .disabled(neighbours.next == nil)
        }
    }

    // MARK: Duo landscape actions

    private static let footerGap: CGFloat = 8
    static var footerHeight: CGFloat { ThreadActionBar.standardHeight + footerGap }

    private func readerFooter(_ id: MailThread.ID) -> some View {
        HStack(spacing: 12) {
            ThreadActionBar(
                done: { leave(id) { await app.markDoneFromThread(id) } },
                snooze: { isSnoozing = true },
                reply: { Task { await app.startAnswer(.reply, to: id) } },
                replyAll: app.replyAllReachesOthers(id) == true ? { Task { await app.startAnswer(.replyAll, to: id) } } : nil,
                forward: { Task { await app.startAnswer(.forward, to: id) } },
                sitsOnTabBar: false
            )
            .fixedSize(horizontal: true, vertical: false)
            .popover(isPresented: $isSnoozing, arrowEdge: .bottom) { snoozeSheet(id) }
            if isFullScreen { QuickReply(id: id, inline: true) }
        }
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.bottom, Self.footerGap)
    }

    private func snoozeSheet(_ id: MailThread.ID) -> some View {
        SnoozeSheet(subject: app.thread(id)?.shownSubject ?? "", isPopover: true) { date, onlyIfNoReply in
            leave(id) { await app.snooze(id, until: date, onlyIfNoReply: onlyIfNoReply) }
        }
        .frame(width: 360)
        .presentationCompactAdaptation(.popover)
    }

    /// One of the bar's actions, its icon and name side by side.
    private func action(_ title: LocalizedStringKey, _ icon: NimbraIcon, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Icon(icon)
                Text(title).nimbraText(.subheadMedium)
            }
            .foregroundStyle(Color.textPrimary)
        }
    }

    // MARK: Keyboard

    private func keys(_ id: MailThread.ID) -> ThreadKeys {
        let neighbours = neighbours(of: id)
        return ThreadKeys(
            id: id,
            previous: neighbours.previous.map { previous in { selection = previous } },
            next: neighbours.next.map { next in { selection = next } },
            done: { leave(id) { await app.markDoneFromThread(id) } },
            snooze: { isSnoozing = true },
            // In Trash it would be for good: that asks first, from the thread's menu.
            trash: app.outsideInbox(id) == .trash ? nil : { leave(id) { await app.trash(id) } },
            spam: app.canReportSpam(id) ? { leave(id) { await app.reportSpam(id) } } : nil,
            back: isFullScreen ? back : nil
        )
    }

    // MARK: Moving on

    private func neighbours(of id: MailThread.ID) -> (previous: MailThread.ID?, next: MailThread.ID?) {
        let threads = app.threads(in: list)
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return (nil, nil) }
        return (
            index > 0 ? threads[index - 1].id : nil,
            index + 1 < threads.count ? threads[index + 1].id : nil
        )
    }

    /// Done or snoozed: the thread leaves the list, and the next one (else the one before)
    /// takes its place, as the Mac moves on.
    private func leave(_ id: MailThread.ID, _ work: @escaping () async -> Void) {
        let neighbours = neighbours(of: id)
        Task {
            await work()
            if app.thread(id) == nil || !app.threads(in: list).contains(where: { $0.id == id }) {
                selection = neighbours.next ?? neighbours.previous
            }
        }
    }
}

/// The quick reply under a thread shown on its own (03 · Thread): the account's avatar,
/// "Reply to" the sender, and Send in the brand gradient. It opens the reply.
private struct QuickReply: View {
    let id: MailThread.ID
    var inline = false
    @Environment(AppModel.self) private var app

    var body: some View {
        Button {
            Task { await app.startAnswer(.reply, to: id) }
        } label: {
            HStack(spacing: 12) {
                if let account = app.account(id.account) {
                    AccountAvatar(account: account, size: 36, initialsSize: 13.5)
                }
                Text("Reply to \(app.thread(id)?.sender?.name ?? "")")
                    .nimbraText(.body)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Icon(.send)
                    .foregroundStyle(Color.onAccent)
                    .frame(width: 44, height: 44)
                    .background(.brandButton, in: .circle)
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .frame(maxWidth: 720)
        .padding(.horizontal, inline ? 0 : 48)
        .padding(.bottom, inline ? 0 : 20)
    }
}
