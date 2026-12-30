import SwiftUI

/// A group's row in a list, opening its conversations: on the stack's path where the list
/// is on one (`pushesPage`), else in the list's own column. A long press shows its menu;
/// it does not swipe, and while selecting it does nothing.
struct SenderGroupLink: View {
    let key: ListingKey
    let sender: String
    let threads: [MailThread]
    let pushesPage: Bool
    @Environment(AppModel.self) private var app

    private var ref: SenderGroupRef { SenderGroupRef(key: key, sender: sender) }

    var body: some View {
        let row = SenderGroupRow(ref: ref, threads: threads)
        if app.isSelecting(in: key) {
            row
        } else {
            link(row)
                .contextMenu { SenderGroupMenu(ref: ref, threads: threads) }
                .ignoresSwipes()
        }
    }

    @ViewBuilder private func link(_ row: SenderGroupRow) -> some View {
        if pushesPage {
            NavigationLink(value: MailboxNavigation.MailboxPage.senderGroup(ref)) { row }
                .buttonStyle(.plain)
        } else {
            NavigationLink {
                SenderGroupView(ref: ref)
            } label: {
                row
            }
            .buttonStyle(.plain)
        }
    }
}
