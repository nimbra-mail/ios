import NimbraCore
import SwiftUI

/// Settings › Spaces. Without Spaces (18 · Spaces · Settings · No Spaces): what they are, the
/// switcher as it will look, three points and New Space. With them (18 · Spaces · Settings):
/// a card per Space (its chip, name, accounts and whether it is muted) with Edit, and New
/// Space; Edit at the top reorders (18 · Spaces · Settings · Reorder): a Space dragged to
/// another place, an account into another Space. New Space here makes it without showing it.
struct SpacesSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: SpaceSheetMode?
    @State private var deleting: NimbraCore.Space?
    @State private var isReordering = false

    var body: some View {
        Group {
            if isReordering, app.hasSpaces {
                SpacesReorderList(deleting: $deleting)
            } else {
                SettingsScreen(title: title) {
                    if app.hasSpaces { spacesCards } else { introduction }
                }
            }
        }
        .background(Color.surfaceRaised)
        .navigationTitle(title)
        .toolbar {
            // `SettingsScreen` has the title in Headline; the list while reordering doesn't.
            if isReordering {
                ToolbarItem(placement: .principal) {
                    title
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if app.hasSpaces {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.smooth) { isReordering.toggle() }
                    } label: {
                        isReordering ? Text("Done") : Text("Edit")
                    }
                    .accessibilityHint(isReordering ? Text(verbatim: "") : Text("Reorder", comment: "Spaces: what Edit in Settings › Spaces does, and the handle a row is dragged by."))
                }
            }
        }
        .onChange(of: app.hasSpaces) { _, has in
            if !has { isReordering = false }
        }
        .spaceEditing($editing, deleting: $deleting)
    }

    private var title: Text {
        Text("Spaces", comment: "Settings: the row and page of Spaces (groups of accounts).")
    }

    /// What the page is about, under its title.
    private func lede(_ text: Text) -> some View {
        text
            .nimbraText(.subhead)
            .foregroundStyle(Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
    }

    // MARK: Without Spaces

    @ViewBuilder
    private var introduction: some View {
        lede(Text("Keep work and life apart: a Space groups your accounts, and Mailboxes shows one at a time.", comment: "Settings › Spaces before there are any: what they are."))
        GroupCard {
            SwitcherPreview()
                .padding(.vertical, 24)
                .padding(.horizontal, 44)
                .frame(maxWidth: .infinity)
        }
        GroupCard {
            point(
                .inbox, title: Text("Its own inbox", comment: "Settings › Spaces: the first point."),
                detail: Text("Mailboxes, All inboxes, search and the From menu show only the Space's accounts.", comment: "Settings › Spaces: under Its own inbox."),
                divider: false
            )
            point(
                .zap, title: Text("Switch in a moment", comment: "Settings › Spaces: the second point."),
                detail: Text("At the bottom of the screen, or swipe sideways on Mailboxes.", comment: "Settings › Spaces: under Switch in a moment."),
                divider: true
            )
            point(
                .bellOff, title: Text("Quiet when muted", comment: "Settings › Spaces: the third point."),
                detail: Text("A muted Space sends no notifications and shows no badge, only a grey dot.", comment: "Settings › Spaces: under Quiet when muted."),
                divider: true
            )
        }
        PrimaryButton("New Space") { editing = .new(shows: false) }
            .padding(.top, 8)
        GroupFootnote(Text("Pick its accounts when you make it. The rest stay as they are.", comment: "Settings › Spaces: under New Space."))
    }

    private func point(_ icon: NimbraIcon, title: Text, detail: Text, divider: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Icon(icon)
                .foregroundStyle(Color.accent)
                .frame(width: 32, height: 32)
                .background(Color.surfaceSelected, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                title
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                detail
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: With Spaces

    @ViewBuilder
    private var spacesCards: some View {
        lede(Text("Each Space has its own inbox, search and From menu. Switch at the bottom of the screen; touch and hold a Space for its menu.", comment: "Settings › Spaces with Spaces: under the page's title."))
        ForEach(app.spaces, id: \.id) { space in
            card(space)
        }
        GroupCard {
            Button { editing = .new(shows: false) } label: {
                ListRow(Text("New Space", comment: "Spaces: the switcher's + button, and the title of its sheet."), icon: .plus, titleColor: .accent, divider: false)
            }
            .buttonStyle(.plain)
        }
    }

    private func card(_ space: NimbraCore.Space) -> some View {
        let members = app.accounts(in: space)
        return GroupCard {
            HStack(spacing: 12) {
                SpaceChip(space)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: space.name)
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: Self.summary(count: members.count, muted: space.muted, offBadge: space.hiddenFromBadge))
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button { editing = .edit(space) } label: {
                    Icon(.pencil)
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Edit Space", comment: "Spaces: the title of the sheet that edits a Space."))
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .contextMenu { SpaceMenu(space: space, editing: $editing, deleting: $deleting) }
            ForEach(members) { account in
                HStack(spacing: 12) {
                    AccountAvatar(account: account, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: account.email)
                            .nimbraText(.body)
                            .foregroundStyle(Color.textPrimary)
                        Text(account.providerLabel)
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 60)
                .padding(.trailing, 16)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// "2 accounts", "No accounts", with " · Muted" for a muted Space.
    static func summary(count: Int, muted: Bool, offBadge: Bool = false) -> String {
        let accounts = count == 0
            ? String(localized: "No accounts", comment: "Settings › Spaces: a Space with no account.")
            : String(localized: "\(count) accounts", comment: "Settings › Spaces: how many accounts a Space has.")
        var parts = [accounts]
        if muted { parts.append(String(localized: "Muted", comment: "Settings › Spaces: after a muted Space's accounts.")) }
        if offBadge { parts.append(String(localized: "Not on badge", comment: "Settings › Spaces: after the accounts of a Space kept off the badge.")) }
        return parts.joined(separator: " · ")
    }
}

/// 18 · Spaces · Settings · Reorder: every Space with its accounts under it, in one list
/// with the system's handles. A Space dragged moves in the switcher, its accounts along; an
/// account dragged under another Space moves there. A Space's delete asks first.
private struct SpacesReorderList: View {
    @Binding var deleting: NimbraCore.Space?
    @Environment(AppModel.self) private var app
    /// The rows as last dragged, until the engine's order comes back.
    @State private var rows: [Row] = []

    enum Row: Hashable, Identifiable {
        case space(String)
        case account(Account.ID)

        var id: String {
            switch self {
            case .space(let id): "space:" + id
            case .account(let id): "account:" + id
            }
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(rows) { row in
                    switch row {
                    case .space(let id):
                        if let space = app.spaces.first(where: { $0.id == id }) { spaceRow(space) }
                    case .account(let id):
                        if let account = app.account(id) { accountRow(account) }
                    }
                }
                .onMove(perform: move)
                .onDelete(perform: delete)
                .listRowBackground(Color.surfaceHover)
            } header: {
                Text("Drag a Space to change its place in the switcher, or drag an account into another Space to move it there.", comment: "Settings › Spaces while reordering.")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .textCase(nil)
                    .padding(.leading, -16)
            }
            .listRowSeparatorTint(Color.borderSubtle)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .environment(\.editMode, .constant(.active))
        .onChange(of: modelRows, initial: true) { _, fresh in rows = fresh }
        // Answered: kept, the Space's row is back; deleted, the engine's order follows.
        .onChange(of: deleting == nil) { _, answered in if answered { rows = modelRows } }
    }

    private func spaceRow(_ space: NimbraCore.Space) -> some View {
        HStack(spacing: 12) {
            SpaceChip(space)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: space.name)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: SpacesSettingsView.summary(count: app.accounts(in: space).count, muted: space.muted, offBadge: space.hiddenFromBadge))
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func accountRow(_ account: Account) -> some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: account.email)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                Text(account.providerLabel)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
        }
        .padding(.leading, 44)
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
        .deleteDisabled(true)
    }

    /// Each Space, then its accounts, as the engine has them.
    private var modelRows: [Row] {
        app.spaces.flatMap { space in [Row.space(space.id)] + app.accounts(in: space).map { Row.account($0.id) } }
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        guard source.count == 1, let from = source.first, rows.indices.contains(from) else { return }
        var moved = rows
        moved.move(fromOffsets: source, toOffset: destination)
        let at = destination > from ? destination - 1 : destination
        guard moved.indices.contains(at) else { return }
        switch rows[from] {
        case .space(let id):
            // Its place among the Spaces; its accounts go along with it.
            let place = moved[..<at].count { if case .space = $0 { true } else { false } }
            let order = moved.compactMap { row -> String? in if case .space(let id) = row { id } else { nil } }
            rows = order.flatMap { id -> [Row] in
                guard let space = app.spaces.first(where: { $0.id == id }) else { return [] }
                return [Row.space(id)] + app.accounts(in: space).map { Row.account($0.id) }
            }
            Task { await app.moveSpace(id, to: place) }
        case .account(let id):
            // The Space it lands under; dropped above the first, it stays where it was.
            guard let target = moved[..<at].last(where: { if case .space = $0 { true } else { false } }),
                  case .space(let space) = target else { return }
            rows = moved
            Task { await app.setAccountSpace(id, to: space) }
        }
    }

    private func delete(_ offsets: IndexSet) {
        guard let index = offsets.first, case .space(let id) = rows[index],
              let space = app.spaces.first(where: { $0.id == id }) else { return }
        // The list takes the row out as it is pressed: rows that still had it would crash it.
        rows.remove(at: index)
        deleting = space
    }
}

/// The switcher as it will look, on Settings › Spaces before there are any: Work shown, Home
/// with unread, and +. Not a control.
private struct SwitcherPreview: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: SpaceRow.itemGap) {
            SpaceItem(
                icon: SpaceIcon.briefcase.rawValue, name: String(localized: "Work", comment: "Spaces: the sample mail's work Space (screenshots)."),
                tint: SpaceTint(app.palette.indices.contains(6) ? app.palette[6].hex : nil), isShown: true
            )
            SpaceItem(icon: SpaceIcon.house.rawValue, name: "", tint: SpaceTint(nil), isShown: false, dot: .unread)
            Spacer(minLength: 0)
            Icon(.plus, size: SpaceItem.glyphSize)
                .foregroundStyle(Color.textSecondary)
                .frame(width: SpaceRow.itemWidth)
        }
        .padding(.horizontal, SpaceRow.inset)
        .frame(height: SpaceSwitcher.height)
        .glassEffect(.regular, in: .capsule)
        .accessibilityHidden(true)
    }
}
