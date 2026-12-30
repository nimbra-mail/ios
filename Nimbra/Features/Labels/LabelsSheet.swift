import NimbraCore
import SwiftUI

/// 15 · Labels: the account's labels with a check on the thread's, each tapped on or off
/// (`relabel`); or, to move it, the label it goes to (`moveToLabel`). New label makes one
/// and puts it on. For a selection, the check is on the labels all of them have, and a tap
/// puts the label on all of them (or takes it off all) as one job (`AppModel+BulkActions`).
struct LabelsSheet: View {
    let request: LabelRequest
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320
    @State private var labelEdit: LabelEdit?

    var body: some View {
        let id = request.thread
        let labels = app.labels(id.account)
        let applied = appliedToAll
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                NavTitle(title: title, subtitle: subtitle)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 4)

                if !labels.isEmpty || showsInbox {
                    GroupCard {
                        if showsInbox {
                            Button {
                                dismiss()
                                Task { await moveToInbox() }
                            } label: {
                                MailboxRow(icon: .inbox, iconColor: .accent, title: Text("Inbox"), divider: false)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(labels) { label in
                            row(label, isApplied: applied.contains(label.id), divider: showsInbox || label.index > 0)
                        }
                    }
                } else {
                    Text(request.mode == .label ? "You have no labels yet." : "Nowhere to move this to yet.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.horizontal, 4)
                }

                GroupCard {
                    Button {
                        // For a selection, it is made; a tap on it then puts it on them all.
                        labelEdit = .new(account: id.account, thread: request.isMany ? nil : id)
                    } label: {
                        MailboxRow(
                            icon: .plus, iconColor: .accent,
                            title: app.account(id.account)?.kind.hasLabels == false ? Text("New folder") : Text("New label"),
                            titleColor: .accent, divider: false
                        )
                    }
                    .buttonStyle(.plain)
                }

                footnote
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetFits(height)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .labelEditing($labelEdit)
    }

    private var title: Text {
        request.mode == .label ? Text("Labels") : Text("Move to")
    }

    /// Move to offers the inbox where the thread is not in it (Done, Spam, Trash, a label);
    /// a selection, from Done, Spam and Trash (the way back the engine has for many).
    private var showsInbox: Bool {
        let source = app.source(of: request.thread)
        guard request.mode == .move, !source.isInboxLike else { return false }
        return !request.isMany || source.restoringAction != nil
    }

    /// The subject, or how many are picked.
    private var subtitle: Text? {
        if request.isMany { return Text("\(request.threads.count) conversations") }
        return app.thread(request.thread).map { Text(verbatim: $0.shownSubject) }
    }

    /// The labels every thread asked about has.
    private var appliedToAll: Set<String> {
        request.threads.dropFirst().reduce(app.labelIDs(of: request.thread)) { $0.intersection(app.labelIDs(of: $1)) }
    }

    private func moveToInbox() async {
        guard request.isMany else {
            await app.moveToInbox(request.thread)
            return
        }
        let source = app.source(of: request.thread)
        guard let restoring = source.restoringAction else { return }
        app.endSelecting()
        await app.runBulk(.restore(restoring, from: source), on: request.threads)
    }

    private var footnote: Text {
        let name = app.account(request.thread.account)?.name ?? ""
        return app.account(request.thread.account)?.kind.hasLabels == true
            ? Text("Labels belong to \(name). Use “Parent/Child” to nest one.")
            : Text("Folders belong to \(name). Use “Parent/Child” to nest one.")
    }

    private func row(_ label: MailLabel, isApplied: Bool, divider: Bool) -> some View {
        Button {
            switch request.mode {
            case .label where request.isMany:
                dismiss()
                let threads = request.threads
                app.endSelecting()
                Task { await app.runBulk(isApplied ? .unlabel(label) : .label(label), on: threads) }
            case .label:
                Task { await app.toggleLabel(label, on: request.thread) }
            case .move where request.isMany:
                dismiss()
                let threads = request.threads
                let leaves = app.source(of: request.thread).isInboxLike
                app.endSelecting()
                Task { await app.runBulk(.move(label, leavesInbox: leaves), on: threads) }
            case .move:
                dismiss()
                Task { await app.move(request.thread, to: label) }
            }
        } label: {
            HStack(spacing: 12) {
                Icon(.tag).foregroundStyle(label.tint)
                Text(verbatim: label.name)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if request.mode == .label, isApplied {
                    Icon(.done).foregroundStyle(Color.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(request.mode == .label && isApplied ? .isSelected : [])
    }
}
