import NimbraCore
import SwiftUI

/// 18 · Spaces · New Space (and Edit Space): its name, its icon (the Letter or one of the
/// kit's glyphs), its colour (none, the accent, or the palette's), and the accounts of other
/// Spaces to move into it, each with the Space it is in now. Over them, the Space as it will
/// look in the bar.
struct SpaceSheet: View {
    let mode: SpaceSheetMode
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon: String?
    @State private var color: String?
    /// The accounts checked to move here.
    @State private var moving: Set<Account.ID> = []
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    preview
                    GroupCard {
                        FieldRow("Name", divider: false) {
                            TextField(text: $name, prompt: Text.fieldPrompt("Name")) { Text("Name") }
                                .textInputAutocapitalization(.words)
                                .submitLabel(.done)
                                .focused($isNaming)
                                .onSubmit(save)
                        }
                    }
                    SectionHeader("ICON")
                    GroupCard { icons }
                    SectionHeader("COLOR")
                    GroupCard { swatches }
                    if !others.isEmpty {
                        SectionHeader("ACCOUNTS")
                        GroupCard {
                            ForEach(Array(others.enumerated()), id: \.element.id) { index, account in
                                accountRow(account, divider: index > 0)
                            }
                        }
                        GroupFootnote(Text("Checked accounts move here from their Space.", comment: "Spaces: under the accounts in New Space and Edit Space."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onAppear(perform: start)
        .onChange(of: name) { _, typed in
            // One line, at most as long as the engine keeps, never half an emoji.
            let line = SpaceName.fitting(typed)
            if line != typed { name = line }
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            GlassIconButton(icon: .x, label: "Cancel") { dismiss() }
            title
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            GlassIconButton(icon: .check, label: isNew ? "Create" : "Save", action: save)
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var title: Text {
        isNew
            ? Text("New Space", comment: "Spaces: the switcher's + button, and the title of its sheet.")
            : Text("Edit Space", comment: "Spaces: the title of the sheet that edits a Space.")
    }

    /// The Space as it shows in the bar, following the name, icon and colour as they change.
    /// What it says is in the fields under it.
    private var preview: some View {
        let tint = SpaceTint(color)
        return HStack(spacing: 8) {
            SpaceGlyph(icon: icon, name: trimmed, size: 22)
                .foregroundStyle(tint.ink)
            Group {
                if trimmed.isEmpty { Text("Name") } else { Text(verbatim: trimmed) }
            }
            .nimbraText(.subheadMedium)
            .foregroundStyle(trimmed.isEmpty ? Color.textFaint : Color.textPrimary)
            .lineLimit(1)
        }
        .padding(.leading, SpaceRow.nameLead)
        .padding(.trailing, SpaceRow.nameEnd)
        .frame(minHeight: 54)
        .background(tint.wash, in: .capsule)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .animation(.smooth(duration: 0.25), value: color)
        .accessibilityHidden(true)
    }

    /// The Letter (the name's first letter), then every icon, in 36 pt tiles; the one picked
    /// on the colour's wash.
    private var icons: some View {
        let tint = SpaceTint(color)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 36, maximum: 36), spacing: 6)], alignment: .leading, spacing: 6) {
            tile(nil, tint: tint, label: Text("Letter", comment: "Spaces: the icon choice that shows the first letter of the Space's name."))
            ForEach(SpaceIcon.allCases) { choice in
                tile(choice.rawValue, tint: tint, label: choice.title)
            }
        }
        .padding(12)
    }

    private func tile(_ choice: String?, tint: SpaceTint, label: Text) -> some View {
        let isPicked = icon == choice
        return Button { icon = choice } label: {
            SpaceGlyph(icon: choice, name: name, size: 20)
                .foregroundStyle(isPicked ? tint.ink : Color.textSecondary)
                .frame(width: 36, height: 36)
                .background {
                    if isPicked { RoundedRectangle(cornerRadius: 10).fill(tint.wash) }
                }
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    /// No color (the accent), then the palette, in one row; the one picked ringed.
    private var swatches: some View {
        HStack(spacing: 0) {
            swatch(nil, label: Text("No color", comment: "Spaces: the colour choice for none (the accent)."))
            ForEach(app.palette, id: \.hex) { choice in
                swatch(choice.hex, label: choice.label)
            }
        }
        .padding(12)
    }

    private func swatch(_ hex: String?, label: Text) -> some View {
        let isPicked = color?.lowercased() == hex
        return Button { color = hex } label: {
            ZStack {
                if let fill = Color(engineHex: hex) {
                    Circle().fill(fill).padding(isPicked ? 5 : 4)
                } else {
                    Circle()
                        .strokeBorder(Color.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .padding(5)
                }
                if isPicked {
                    Circle().strokeBorder(Color.textPrimary, lineWidth: 2)
                }
            }
            .frame(width: 28, height: 28)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func accountRow(_ account: Account, divider: Bool) -> some View {
        let isChecked = moving.contains(account.id)
        return Button {
            if isChecked { moving.remove(account.id) } else { moving.insert(account.id) }
        } label: {
            HStack(spacing: 12) {
                AccountAvatar(account: account, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: account.name)
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                    Text(verbatim: account.email)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let space = app.space(of: account.id) {
                    Text(verbatim: space.name)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
                Icon(.check)
                    .foregroundStyle(Color.accent)
                    .opacity(isChecked ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Divider().overlay(Color.borderSubtle) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }

    // MARK: State

    private var isNew: Bool {
        if case .new = mode { true } else { false }
    }

    private var editing: NimbraCore.Space? {
        if case .edit(let space) = mode { space } else { nil }
    }

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    /// The accounts not in this Space (every account for a new one), to move here.
    private var others: [Account] {
        guard let editing else { return app.allAccounts }
        return app.allAccounts.filter { $0.space != editing.id }
    }

    private func start() {
        if let editing {
            name = editing.name
            icon = SpaceIcon(editing.icon)?.rawValue
            color = editing.color?.lowercased()
        } else {
            name = ""
            icon = nil
            color = app.newSpaceColor
        }
        isNaming = true
    }

    private func save() {
        let name = trimmed
        guard !name.isEmpty else { return }
        let icon = icon
        let color = color
        let mode = mode
        // In the accounts' order, as the engine lists them.
        let checked = moving
        let ordered = app.allAccounts.map(\.id).filter { checked.contains($0) }
        dismiss()
        Task {
            switch mode {
            case .new(let shows):
                await app.addSpace(name: name, icon: icon, color: color, moving: ordered, shows: shows)
            case .edit(let space):
                await app.updateSpace(space.id, name: name, icon: icon, color: color)
                for account in ordered { await app.setAccountSpace(account, to: space.id) }
            }
        }
    }
}
