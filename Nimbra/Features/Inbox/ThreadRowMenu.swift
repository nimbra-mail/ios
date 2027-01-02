import NimbraCore
import SwiftUI

/// A thread row's context menu, as the Mac's row menu (desktop's `menus.rs`): read, star,
/// Done or Move to inbox, Label and Move to, Trash, Report spam, Find related and Open in
/// Gmail. The Inbox's rows and every mailbox's list show it.
struct ThreadRowMenu: View {
    let thread: MailThread
    /// The list the row is in.
    let mailbox: Mailbox
    /// The Labels sheet, presented by the list.
    @Binding var labelling: LabelRequest?
    /// Delete forever, asked first by the list (`deletesForever`); only in Trash.
    @Binding var deleting: MailThread.ID?
    /// "Always show in…", its sheet presented by the list (`sortsSender`).
    @Binding var sorting: MailThread.ID?
    /// Starts selecting in the list with this row picked; nil where the list cannot select.
    var select: (() -> Void)?
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        let id = thread.id
        if let select {
            Button("Select", action: select)
            Divider()
        }
        Button(thread.isUnread ? "Mark as read" : "Mark as unread") {
            Task { thread.isUnread ? await app.markRead(id) : await app.markUnread(id) }
        }
        Button(thread.isStarred ? "Remove star" : "Star") {
            Task { await app.toggleStar(id) }
        }
        if mailbox != .drafts {
            StarSenderItems(id: id, showsIcons: false)
        }
        if mailbox.isInboxLike {
            Button("Mark done") { Task { await app.markDone(id) } }
        } else if mailbox.restoringAction != nil {
            Button("Move to inbox") { Task { await app.moveToInbox(id) } }
        }
        // Where a label is a folder (IMAP, Microsoft), labelling moves the thread: Move to does it.
        if app.account(id.account)?.kind.hasLabels != false {
            Button("Label…") { labelling = LabelRequest(thread: id, mode: .label) }
        }
        Button("Move to…") { labelling = LabelRequest(thread: id, mode: .move) }
        if app.sortsSender(id) {
            Button("Always show in…") { sorting = id }
        }
        Divider()
        if mailbox == .trash {
            Button("Delete forever", role: .destructive) { deleting = id }
        } else {
            Button("Move to trash", role: .destructive) { Task { await app.trash(id) } }
        }
        if mailbox != .spam, mailbox != .trash {
            Button("Report spam", role: .destructive) { Task { await app.reportSpam(id) } }
        }
        // Without glyphs, as the rest of the row's menu.
        RelatedMailItems(id: id, showsIcons: false)
        Divider()
        Button("Copy Nimbra link") { Task { await app.copyMessageLink(to: id) } }
        if let gmail = app.gmailURL(for: id) {
            Button("Open in Gmail") { openURL(gmail) }
        }
    }
}

/// Find related, as on the Mac: mail from the thread's other person, all mail with them,
/// and mail with its subject, each opening Search (`AppModel.findRelated`). An item the
/// thread has nothing for (no one else on it, no subject) is left out.
struct RelatedMailItems: View {
    let id: MailThread.ID
    /// Only these (the thread's More menu offers the subject alone; a person's menu the
    /// person's two).
    var only: Set<RelatedMail> = Set(RelatedMail.allCases)
    /// The person searched for, when not the thread's (`AppModel.relatedPerson`).
    var person: String?
    /// The kit's glyph beside each, as the menu's other items have them or not.
    var showsIcons = true
    @Environment(AppModel.self) private var app

    var body: some View {
        if let thread = app.thread(id) {
            let person = person ?? app.relatedPerson(of: thread)
            let items = RelatedMail.allCases.filter { only.contains($0) && $0.query(person: person, subject: thread.subject) != nil }
            if !items.isEmpty {
                Divider()
                ForEach(items, id: \.self) { related in
                    Button {
                        app.findRelated(related, of: id, person: person)
                    } label: {
                        if showsIcons {
                            Label { title(related, person: person ?? "") } icon: { Image(icon(related).rawValue) }
                        } else {
                            title(related, person: person ?? "")
                        }
                    }
                }
            }
        }
    }

    private func title(_ related: RelatedMail, person: String) -> Text {
        // A menu breaks a long address by hyphenating it ("northwind.stu-dio"): it may
        // break after its "@" and dots instead.
        let shown = RelatedMail.shown(person)
            .replacingOccurrences(of: "@", with: "@\u{200B}")
            .replacingOccurrences(of: ".", with: ".\u{200B}")
        return switch related {
        case .from: Text("Mail from \(shown)")
        case .with: Text("All mail with \(shown)")
        case .subject: Text("Mail with this subject")
        }
    }

    /// The Mac's glyphs for them.
    private func icon(_ related: RelatedMail) -> NimbraIcon {
        switch related {
        case .from: .search
        case .with: .users
        case .subject: .file
        }
    }
}
