import SwiftUI

/// 08 · Settings · Lists and swipes: the swipes on a conversation's row, as on the Mac, then
/// how a list's rows look. A preview over them shows each choice on two sample rows.
struct ListSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(Swipes.Key.right) private var right = Swipes.standard.right
    @AppStorage(Swipes.Key.left) private var left = Swipes.standard.left
    @AppStorage(Swipes.Key.leftFull) private var leftFull = Swipes.standard.leftFull
    @AppStorage(InboxType.key) private var inboxType = InboxType.standard
    @AppStorage(ListLook.accountNamesKey) private var accountNames = ListLook.accountNamesByDefault

    var body: some View {
        SettingsScreen(title: Text("Lists and swipes")) {
            if !staysInSight { SwipePreview() }

            SectionHeader("SWIPE ACTIONS")
            GroupCard {
                SwipeChoiceRow(title: Text("Swipe right"), divider: false, selection: $right)
                SwipeChoiceRow(title: Text("Swipe left"), selection: $left)
                SwipeChoiceRow(title: Text("Full swipe left"), selection: $leftFull)
            }
            GroupFootnote(footnote)

            SectionHeader("LAYOUT")
            GroupCard {
                SettingsToggleRow(title: Text("Subject on its own line"), icon: .list, divider: false, isOn: app.preference(\.subjectOwnLine))
                // Only a list of several accounts has rows to tell apart.
                if app.accounts.count > 1 {
                    SettingsToggleRow(title: Text("Account names"), icon: .users, isOn: $accountNames)
                }
                SettingsToggleRow(title: Text("Group messages into conversations"), icon: .mail, isOn: app.preference(\.conversations))
                SettingsToggleRow(title: Text("Group mail by sender"), icon: .users, isOn: app.preference(\.groupBySender))
            }
            GroupFootnote("Replies sit together in one row. Off, the list shows each email on its own. Lists and search then need a connection.")
            GroupFootnote("Conversations with one person or service share one row.")

            SectionHeader("STAR")
            GroupCard {
                ForEach(StarSettingsRow.shown(starredFirst: inboxType == .starredFirst, autoStar: app.preferences.starredSendersOn), id: \.self) {
                    starRow($0)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if staysInSight {
                SwipePreview()
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .background(Color.surfaceRaised)
            }
        }
        // The count of senders, shown on their row.
        .task { await app.loadPreferences() }
    }

    @ViewBuilder
    private func starRow(_ row: StarSettingsRow) -> some View {
        switch row {
        case .starredFirst:
            SettingsToggleRow(title: Text("Starred first"), icon: .star, divider: false, isOn: Binding {
                inboxType == .starredFirst
            } set: { inboxType = $0 ? .starredFirst : .standard })
        case .collapse:
            SettingsToggleRow(
                title: Text("Collapse starred emails"), icon: .star,
                detail: Text("Only the newest show, with Show all for the rest. Off, the section lists every one."),
                isOn: app.preference(\.collapseStarred)
            )
        case .autoStar:
            SettingsToggleRow(
                title: Text("Auto-star selected senders"), icon: .star,
                detail: Text("New mail from the people you pick gets a star."),
                isOn: app.preference(\.starredSendersOn)
            )
        case .senderList:
            NavigationLink(value: SettingsRoute.starredSenders) {
                ListRow(Text("Starred sender list"), detail: Text("See who is on the list and remove them."), icon: .users) {
                    ListRowValue(Text(app.starredSenders.count, format: .number))
                    ListRowChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// The preview stays over the choices, unless it would leave them no room.
    private var staysInSight: Bool {
        !dynamicTypeSize.isAccessibilitySize && verticalSizeClass != .compact
    }

    private var footnote: LocalizedStringKey {
        switch (left, leftFull) {
        case (.none, .none): "With no action, swiping left does nothing."
        case _ where left == leftFull: "Both places have the same action, so one button shows."
        default: "A full swipe runs the button at the edge."
        }
    }
}

/// A swipe's action to pick, its glyph on the colour its button has.
private struct SwipeChoiceRow: View {
    let title: Text
    var divider = true
    @Binding var selection: SwipeChoice

    var body: some View {
        Menu {
            SwipeChoicePicker(title: title, selection: $selection)
        } label: {
            HStack(spacing: 12) {
                Icon(selection.icon, size: 16)
                    .foregroundStyle(Color.onAccent)
                    .frame(width: 28, height: 28)
                    .background(selection.tint, in: .rect(cornerRadius: 9))
                title
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ListRowValue(Text(selection.label))
                Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Divider().overlay(Color.borderSubtle) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// The actions a swipe can have, the one picked checked.
struct SwipeChoicePicker: View {
    let title: Text
    @Binding var selection: SwipeChoice

    var body: some View {
        Picker(selection: $selection) {
            ForEach(SwipeChoice.allCases) { Text($0.label).tag($0) }
        } label: {
            title
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

private extension SwipeChoice {
    /// The glyph and colour of its button (`ThreadSwipes.action`).
    var icon: NimbraIcon {
        switch self {
        case .none: .x
        case .done: .done
        case .snooze: .clock
        case .trash: .trash
        case .read: .mailOpen
        case .star: .star
        }
    }

    var tint: Color {
        switch self {
        case .none: .textTertiary
        case .done: SwipeAction.Role.done.tint
        case .snooze: SwipeAction.Role.snooze.tint
        case .trash: SwipeAction.Role.destructive.tint
        case .read: SwipeAction.Role.read.tint
        case .star: SwipeAction.Role.star.tint
        }
    }
}
