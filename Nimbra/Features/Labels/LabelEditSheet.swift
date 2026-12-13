import SwiftUI

/// 15 · Labels · Edit label and New label (inside): the label's own name, its colour (the
/// Mac's swatches), and under Nest under, the label it goes inside (Top level, or any label but itself and those inside
/// it), as a tree. One design for every kind of account: Gmail's labels, a server's
/// folders. Saved, the engine renames or makes it there, the labels inside going along.
struct LabelEditSheet: View {
    let edit: LabelEdit
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LabelFolds.key) private var folds = ""
    @State private var name = ""
    /// The label it goes inside, by name; nil at the top.
    @State private var parent: String?
    /// Its colour (`#rrggbb`), nil for none.
    @State private var color: String?
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    nameField
                    SectionHeader("COLOR")
                    GroupCard {
                        ColorSwatches(palette: app.palette, selection: color) { color = $0 }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                    GroupFootnote(colorFootnote)
                    SectionHeader("NEST UNDER")
                    GroupCard { places }
                    GroupFootnote(footnote)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onAppear(perform: start)
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 0) {
            GlassIconButton(icon: .x, label: "Cancel") { dismiss() }
            NavTitle(title: title, subtitle: subtitle.map { Text(verbatim: $0) })
                .frame(maxWidth: .infinity)
            GlassIconButton(icon: .check, label: isNew ? "Create" : "Save", action: save)
                .disabled(own.isEmpty)
                .opacity(own.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
    }

    private var nameField: some View {
        TextField(text: $name, prompt: hasLabels ? Text.fieldPrompt("Label name") : Text.fieldPrompt("Folder name")) {
            hasLabels ? Text("Label name") : Text("Folder name")
        }
            .nimbraText(.body)
            .foregroundStyle(Color.textPrimary)
            .tint(Color.accent)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .focused($isNaming)
            .onSubmit(save)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(Color.surfaceHover, in: .rect(cornerRadius: 18))
    }

    /// Top level, then every label it can go inside.
    @ViewBuilder
    private var places: some View {
        place(nil, own: Text("Top level"), depth: 0, tint: nil, divider: false)
        ForEach(choices) { node in
            place(node.label.name, own: Text(verbatim: node.own), depth: node.depth, tint: node.tint, divider: true)
        }
    }

    private func place(_ name: String?, own: Text, depth: Int, tint: Color?, divider: Bool) -> some View {
        let isChosen = parent == name
        return Button {
            parent = name
        } label: {
            HStack(spacing: 12) {
                if let tint { Icon(.tag).foregroundStyle(tint) }
                own
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if isChosen { Icon(.check).foregroundStyle(Color.accent) }
            }
            .padding(.leading, 16 + 22 * CGFloat(depth))
            .padding(.trailing, 16)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    // MARK: State

    private var account: Account.ID {
        switch edit {
        case .new(let account, _, _), .rename(_, let account), .delete(_, let account): account
        }
    }

    private var isNew: Bool {
        if case .new = edit { true } else { false }
    }

    /// The label edited, by name.
    private var editing: String? {
        if case .rename(let label, _) = edit { label.name } else { nil }
    }

    private var labels: [MailLabel] { app.labels(account) }

    private var choices: [LabelTree.Node] {
        LabelTree.nodes(labels, leaving: editing)
    }

    /// The name typed, without a "/" at either end.
    private var own: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .trimmingCharacters(in: .whitespaces)
    }

    /// Its whole name once saved: "Parent/Name".
    private var path: String {
        parent.map { "\($0)/\(own)" } ?? own
    }

    private var title: Text {
        switch (isNew, hasLabels) {
        case (true, true): Text("New label")
        case (false, true): Text("Edit label")
        case (true, false): Text("New folder")
        case (false, false): Text("Edit folder")
        }
    }

    /// Labels (Gmail, JMAP) or folders (IMAP, Microsoft): the words follow the account.
    private var hasLabels: Bool {
        app.account(account)?.kind.hasLabels ?? true
    }

    /// Where it is (Edit: its path as it will be), or where it is made (New: "In …").
    private var subtitle: String? {
        if isNew {
            return parent.map { String(localized: "In \(LabelTree.shown($0))") }
        }
        return own.isEmpty ? nil : LabelTree.shown(path)
    }

    /// Where its colour is kept: in Gmail (which shows it too), else on this iPhone.
    private var colorFootnote: Text {
        app.account(account)?.kind == .gmail
            ? Text("Gmail keeps its color, so it shows there too.")
            : Text("Its color is kept on this iPhone.")
    }

    private var footnote: Text {
        let gmail = app.account(account)?.kind == .gmail
        switch edit {
        case .rename(let label, _):
            let inside = labels.filter { LabelTree.isInside($0.name, of: label.name) }
            let where_ = gmail ? String(localized: "Renamed and moved in Gmail too.") : String(localized: "Renamed and moved on your mail server too.")
            switch inside.count {
            case 0:
                return Text(verbatim: where_)
            case 1:
                let child = TreeName.own(inside[0].name, in: label.name)
                return hasLabels
                    ? Text("\(child), the label inside it, moves along, folds and all. \(where_)")
                    : Text("\(child), the folder inside it, moves along, folds and all. \(where_)")
            default:
                return hasLabels
                    ? Text("The \(inside.count) labels inside it move along, folds and all. \(where_)")
                    : Text("The \(inside.count) folders inside it move along, folds and all. \(where_)")
            }
        case .new(_, let thread, _):
            let made: String
            if let parent {
                let own = TreeName.own(parent, in: LabelTree.parent(of: parent, among: Set(labels.map(\.name))))
                made = gmail ? String(localized: "Made in Gmail too, inside \(own).") : String(localized: "Made on your mail server too, inside \(own).")
            } else {
                made = gmail ? String(localized: "Made in Gmail too.") : String(localized: "Made on your mail server too.")
            }
            return thread == nil ? Text(verbatim: made) : Text("It goes on this conversation. \(made)")
        case .delete:
            return Text(verbatim: "")
        }
    }

    // MARK: Actions

    private func start() {
        switch edit {
        case .new(_, _, let inside):
            parent = inside
            name = ""
            color = nil
        case .rename(let label, _):
            color = labels.first { $0.id == label.id }?.color
            let names = Set(labels.map(\.name))
            parent = LabelTree.parent(of: label.name, among: names)
            name = TreeName.own(label.name, in: parent)
        case .delete:
            break
        }
        isNaming = true
    }

    private func save() {
        guard !own.isEmpty else { return }
        let edit = edit
        let path = path
        let account = account
        let color = color
        dismiss()
        Task {
            switch edit {
            case .new(_, let thread, _):
                guard let label = await app.createLabel(path, in: account) else { return }
                if color != nil { await app.setLabelColor(label, color, in: account) }
                guard let thread else { return }
                if !app.labelIDs(of: thread).contains(label.id) { await app.toggleLabel(label, on: thread) }
            case .rename(let label, _):
                // The colour first: a renamed folder keeps it.
                let current = app.labels(account).first { $0.id == label.id } ?? label
                if current.color != color { await app.setLabelColor(current, color, in: account) }
                guard path != label.name else { return }
                if await app.renameLabel(label, to: path, in: account) {
                    folds = LabelFolds.renamed(label.name, to: path, in: account, folds)
                }
            case .delete:
                break
            }
        }
    }
}

/// A label's own part of its name, inside `parent` (the whole name at the top).
private enum TreeName {
    static func own(_ name: String, in parent: String?) -> String {
        guard let parent, name.hasPrefix(parent + "/") else { return name }
        return String(name.dropFirst(parent.count + 1))
    }
}
