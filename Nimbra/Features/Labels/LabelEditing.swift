import SwiftUI

/// New label and Edit label (the sheet: a name and the label it goes inside), and Delete
/// label, confirmed first, as the Mac asks them (`labels.rs`).
struct LabelEditing: ViewModifier {
    @Binding var edit: LabelEdit?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .sheet(item: naming) { LabelEditSheet(edit: $0) }
            .confirmationDialog(deleteTitle, isPresented: isDeleting, titleVisibility: .visible) {
                Button(role: .destructive) { delete() } label: {
                    kind?.hasLabels == false ? Text("Delete folder") : Text("Delete label")
                }
                Button("Cancel", role: .cancel) { edit = nil }
            } message: {
                deleteMessage
            }
    }

    // MARK: Naming

    /// The edit while it is a name to type (New label, Edit label).
    private var naming: Binding<LabelEdit?> {
        Binding {
            switch edit {
            case .new, .rename: edit
            default: nil
            }
        } set: { if $0 == nil, !isDeleting.wrappedValue { edit = nil } }
    }

    // MARK: Deleting

    private var isDeleting: Binding<Bool> {
        Binding {
            if case .delete = edit { true } else { false }
        } set: { if !$0, naming.wrappedValue == nil { edit = nil } }
    }

    /// The kind of account whose label is being deleted.
    private var kind: Account.Kind? {
        guard case .delete(_, let account) = edit else { return nil }
        return app.account(account)?.kind
    }

    private var deleteTitle: Text {
        if case .delete(let label, _) = edit { Text("Delete “\(label.name)”?") } else { Text(verbatim: "") }
    }

    private var deleteMessage: Text {
        switch kind {
        case .gmail: Text("The label is removed from Gmail. The mail it was on stays where it is.")
        case .jmap: Text("The label is removed from your mail server. The mail it was on stays where it is.")
        default: Text("The folder is removed from your mail server. The mail it was on stays where it is.")
        }
    }

    private func delete() {
        guard case .delete(let label, let account) = edit else { return }
        edit = nil
        Task { await app.deleteLabel(label, in: account) }
    }
}

extension View {
    /// Asks for a label's name and place, or to confirm deleting it, while `edit` is set.
    func labelEditing(_ edit: Binding<LabelEdit?>) -> some View {
        modifier(LabelEditing(edit: edit))
    }
}
