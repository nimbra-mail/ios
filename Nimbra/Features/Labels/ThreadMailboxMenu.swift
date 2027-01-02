import SwiftUI

/// The thread ⋯ menu's Label, Move to, Star, Filter messages like this and Block sender (12 · Block sender), after the
/// hairline the design draws before Block sender.
struct ThreadMailboxMenu: View {
    let id: MailThread.ID
    /// The Labels sheet, presented by the screen the menu is on.
    @Binding var labelling: LabelRequest?
    /// A new filter made from the thread, presented there too.
    @Binding var filtering: FilterForm?
    /// Block sender while Gatekeeper asks about them: its own answer, whose Undo makes them wait
    /// again. Nil for any other mail.
    var blockAsked: (() -> Void)?
    /// Off where the screen has its own Star button.
    var hasStar = true
    @Environment(AppModel.self) private var app

    var body: some View {
        // Where a label is a folder (IMAP, Microsoft), labelling moves the thread: Move to does it.
        if app.account(id.account)?.kind.hasLabels != false {
            Button {
                labelling = LabelRequest(thread: id, mode: .label)
            } label: {
                Label { Text("Label") } icon: { Image(NimbraIcon.tag.rawValue) }
            }
        }
        Button {
            labelling = LabelRequest(thread: id, mode: .move)
        } label: {
            Label { Text("Move to") } icon: { Image(NimbraIcon.folder.rawValue) }
        }
        if hasStar {
            let starred = app.thread(id)?.isStarred ?? false
            Button {
                Task { await app.toggleStar(id) }
            } label: {
                Label { Text(starred ? "Remove star" : "Star") } icon: { Image(NimbraIcon.star.rawValue) }
            }
        }
        // Star {address} reads under Filter messages like this, as on the Mac. The action bar's
        // menu (no Star of its own) opens upward and lists from the bottom.
        let starSender = StarSenderItems(id: id, people: app.starrableSender(of: id).map { [$0] } ?? [])
        if !hasStar { starSender }
        if app.filterSender(of: id) != nil {
            Button {
                filtering = app.filterForm(like: id)
            } label: {
                Label { Text("Filter messages like this") } icon: { Image(NimbraIcon.sort.rawValue) }
            }
        }
        if hasStar { starSender }
        Divider()
        if app.isBlocked(id) {
            Button {
                Task { await app.unblockSender(of: id) }
            } label: {
                Label { Text("Unblock sender") } icon: { Image(NimbraIcon.ban.rawValue) }
            }
        } else {
            Button(role: .destructive) {
                if let blockAsked { return blockAsked() }
                Task { await app.blockSender(of: id) }
            } label: {
                Label { Text("Block sender") } icon: { Image(NimbraIcon.ban.rawValue) }
            }
        }
    }
}
