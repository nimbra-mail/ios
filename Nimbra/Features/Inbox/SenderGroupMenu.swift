import SwiftUI

/// A group row's menu: the list's row menu, for all the conversations it holds.
struct SenderGroupMenu: View {
    let ref: SenderGroupRef
    /// The group's conversations as listed.
    let threads: [MailThread]
    @Environment(AppModel.self) private var app

    var body: some View {
        let mailbox = ref.key.mailbox
        if threads.contains(where: \.isUnread) {
            Button("Mark as read") { Task { await app.markGroupRead(threads) } }
        }
        if app.canMoveGroup(ref, threads) {
            Button("Move to…") { app.moveGroup(ref, threads) }
        }
        if mailbox.isInboxLike {
            Button("Mark done") { app.askGroup(.done, ref, threads) }
        }
        Divider()
        if mailbox == .trash {
            Button("Delete forever", role: .destructive) { app.askGroup(.deleteForever, ref, threads) }
        } else {
            Button("Move to trash", role: .destructive) { app.askGroup(.trash, ref, threads) }
        }
    }
}
