import SwiftUI

/// What the keyboard can do to the thread shown beside the list (iPad): published for the
/// scene by `ThreadColumn` (`focusedSceneValue`), run by `MailCommands` and
/// `MailKeyAlternates`.
struct ThreadKeys {
    let id: MailThread.ID
    /// The thread above and below in the list; nil at its ends.
    let previous: (() -> Void)?
    let next: (() -> Void)?
    let done: () -> Void
    let snooze: () -> Void
    /// Nil in Trash, where it would be for good: that asks first, from the thread's menu.
    let trash: (() -> Void)?
    /// Report spam (the Mac's `!`); nil in Spam and Trash.
    var spam: (() -> Void)?
    /// Back to the list from the thread shown on its own (03 · Thread); nil beside it.
    let back: (() -> Void)?
}

extension FocusedValues {
    @Entry var threadKeys: ThreadKeys?
}

extension AppModel {
    /// Nothing covers the mail (Compose, Search, Settings, adding an account, an alert):
    /// the keyboard's mail shortcuts apply. Under a sheet, its keys are its own.
    var mailIsInFront: Bool {
        phase == .signedIn && composer == nil && !isSearching && !showsSettings && addingAccount == nil
            && !isAskingForNotifications && alert == nil
    }
}

/// The hardware keyboard's shortcuts, as on the Mac (desktop's `shortcuts.rs`): in the iPad's
/// menu bar and in the list holding ⌘ shows. Single keys act on the thread shown only while
/// nothing covers the mail (`mailIsInFront`); text being typed keeps its keys. ⌫, the
/// arrows and Esc, which iPadOS keeps for itself, are `MailKeyAlternates`.
struct MailCommands: Commands {
    let app: AppModel
    @FocusedValue(\.threadKeys) private var keys

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New message") { Task { await app.compose() } }
                .keyboardShortcut("n")
                .disabled(!app.mailIsInFront || app.defaultFrom == nil)
        }
        CommandMenu("Message") {
            Button("Reply") { answer(.reply) }
                .keyboardShortcut("r", modifiers: [])
                .disabled(shown == nil)
            Button("Reply all") { answer(.replyAll) }
                .keyboardShortcut("a", modifiers: [])
                .disabled(shown.map { app.replyAllReachesOthers($0.id) == false } ?? true)
            Button("Forward") { answer(.forward) }
                .keyboardShortcut("f", modifiers: [])
                .disabled(shown == nil)
            Button("Forward as attachment") { answer(.forwardAsAttachment) }
                .keyboardShortcut("f", modifiers: .shift)
                .disabled(shown == nil)
            Divider()
            Button("Done") { shown?.done() }
                .keyboardShortcut("e", modifiers: [])
                .disabled(shown == nil)
            Button("Snooze") { shown?.snooze() }
                .keyboardShortcut("h", modifiers: [])
                .disabled(shown == nil)
            Button("Move to trash") { shown?.trash?() }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(shown?.trash == nil)
            Button("Report spam") { shown?.spam?() }
                .keyboardShortcut("!", modifiers: [])
                .disabled(shown?.spam == nil)
            Divider()
            Button(thread?.isStarred == true ? "Unstar" : "Star") {
                guard let id = shown?.id else { return }
                Task { await app.toggleStar(id) }
            }
            .keyboardShortcut("s", modifiers: [])
            .disabled(thread == nil)
            Button(thread?.isUnread == true ? "Mark as read" : "Mark as unread") {
                guard let id = shown?.id else { return }
                Task {
                    if app.thread(id)?.isUnread == true { await app.markRead(id) } else { await app.markUnread(id) }
                }
            }
            .keyboardShortcut("u", modifiers: [])
            .disabled(thread == nil)
            Divider()
            // The toast's Undo: Done, Trash, a snooze, a message being sent.
            Button("Undo") {
                guard let action = app.toast?.action, action.isUndo else { return }
                Task { await app.run(action) }
            }
            .keyboardShortcut("z", modifiers: [])
            .disabled(!app.mailIsInFront || app.toast?.action?.isUndo != true)
        }
        CommandMenu("Mailbox") {
            Button("Next thread") { shown?.next?() }
                .keyboardShortcut("j", modifiers: [])
                .disabled(shown?.next == nil)
            Button("Previous thread") { shown?.previous?() }
                .keyboardShortcut("k", modifiers: [])
                .disabled(shown?.previous == nil)
            Divider()
            Button("Search") { app.isSearching = true }
                .keyboardShortcut("f")
                .disabled(!app.mailIsInFront)
            Button("Check for new mail") { Task { await app.refreshAll() } }
                .keyboardShortcut("r")
                .disabled(!app.mailIsInFront)
        }
    }

    /// The thread's keys, while nothing covers it.
    private var shown: ThreadKeys? {
        app.mailIsInFront ? keys : nil
    }

    private var thread: MailThread? {
        shown.flatMap { app.thread($0.id) }
    }

    private func answer(_ answer: Answer) {
        guard let id = shown?.id else { return }
        Task { await app.startAnswer(answer, to: id) }
    }
}

/// The keys iPadOS keeps for itself, for the thread shown (`PriorityKeys`): ⌫ ⌦ and ⌘⌫
/// move it to Trash, ↓ and ↑ go to the next and previous thread (J and K), and Esc goes
/// back to the list from the thread on its own. While selecting, Esc cancels and ⌘A
/// selects all.
struct MailKeyAlternates: View {
    @Environment(AppModel.self) private var app
    @FocusedValue(\.threadKeys) private var keys

    var body: some View {
        let keys = app.mailIsInFront ? keys : nil
        var actions: [PriorityKeys.Key: () -> Void] = [:]
        if let trash = keys?.trash {
            // ⌫ (`inputDelete` is backspace), ⌘⌫, and ⌦ as the keyboard sends it.
            actions[.init(input: UIKeyCommand.inputDelete)] = trash
            actions[.init(input: UIKeyCommand.inputDelete, modifiers: .command)] = trash
            actions[.init(input: "\u{7F}")] = trash
            actions[.init(input: "\u{F728}")] = trash
        }
        if let next = keys?.next { actions[.init(input: UIKeyCommand.inputDownArrow)] = next }
        if let previous = keys?.previous { actions[.init(input: UIKeyCommand.inputUpArrow)] = previous }
        if let back = keys?.back { actions[.init(input: UIKeyCommand.inputEscape)] = back }
        // MARK: Selection: Esc cancels, ⌘A picks every row (the system's Select All is the
        // text's, so it is taken here only while selecting).
        if app.mailIsInFront, app.selection != nil {
            actions[.init(input: UIKeyCommand.inputEscape)] = { app.endSelecting() }
            actions[.init(input: "a", modifiers: .command)] = { Task { await app.selectAll() } }
        }
        return PriorityKeys(actions: actions)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
