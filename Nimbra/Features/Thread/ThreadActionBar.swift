import SwiftUI

/// Reading actions in one Liquid Glass capsule, at the tab bar's place or at the bottom
/// of the Duo's landscape reader. Delete says what it does for the selected mailbox.
struct ThreadActionBar<More: View>: View {
    let done: () -> Void
    let snooze: () -> Void
    /// What Delete is called: Move to trash, or Delete forever.
    var trashTitle: LocalizedStringKey = "Move to trash"
    var trash: (() -> Void)? = nil
    let reply: () -> Void
    /// The iPhone's: Reply asks which when the message went to several people.
    var replyChoices: ReplyChoices?
    var replyAll: (() -> Void)? = nil
    var forward: (() -> Void)?
    var sitsOnTabBar = true
    /// Each action's name under its icon, as the tab bar has them.
    var showsNames = false
    /// The ⋯ menu's items; none leaves the menu out.
    @ViewBuilder var more: More
    /// Beside a narrow list (an iPhone Duo's open portrait): 46 pt actions.
    @Environment(\.threadActionsAreCompact) private var isCompact
    @Environment(\.threadActionsMatchTabBarHeight) private var matchesTabBarHeight
    /// Kept clear of the screen's leading part (an iPhone Duo's thread alone in landscape).
    @Environment(\.threadActionsLeading) private var leading

    var body: some View {
        HStack(spacing: 0) {
            action("Done", .done, done)
            action("Snooze", .clock, snooze)
            if let trash { action(trashTitle, name: "Trash", .trash, trash) }
            if hasMore {
                replyButton
            } else {
                action("Reply", .reply, reply)
                if let replyAll { action("Reply all", .replyAll, replyAll) }
            }
            if let forward { action("Forward", .forward, forward) }
            if hasMore {
                Menu { more } label: { label("More", .more) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("More"))
            }
        }
        .padding(.horizontal, Self.horizontalInset)
        .padding(.vertical, Self.verticalInset)
        .frame(maxWidth: named ? Self.namedWidth : nil)
        .glassEffect(.regular.interactive(), in: .capsule)
        // Centred on the tab bar's pill, which sits lower than the safe area's edge; moved,
        // not padded, so the page's inset keeps the capsule's height and its last lines
        // clear it.
        .offset(y: sitsOnTabBar ? height / 2 - Self.pillCenterOverSafeArea : 0)
        .frame(maxWidth: .infinity)
        .padding(.leading, leading)
        .padding(.horizontal, named ? Self.namedMargin : 0)
    }

    private var hasMore: Bool { More.self != EmptyView.self }

    /// No room for names beside a narrow list.
    private var named: Bool { showsNames && !isCompact }

    /// Reply, the bar's main action. To several people it asks: only the person who wrote, or
    /// everyone.
    @ViewBuilder
    private var replyButton: some View {
        if let replyChoices, let replyAll {
            Menu {
                Button(action: reply) {
                    Label {
                        if let name = replyChoices.name { Text("Reply to \(name)") } else { Text("Reply") }
                    } icon: { Icon(.reply) }
                }
                Button(action: replyAll) {
                    Label { Text("Reply all (\(replyChoices.count))") } icon: { Icon(.replyAll) }
                }
            } label: {
                label("Reply", .replyAll, isMain: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Reply, options"))
        } else {
            Button(action: reply) { label("Reply", .reply, isMain: true) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Reply"))
        }
    }

    /// The named bar's widest, and the least it keeps from the screen's sides.
    private static var namedWidth: CGFloat { 370 }
    private static var namedMargin: CGFloat { 16 }
    /// Each action's width.
    private static var actionWidth: CGFloat { 64 }
    /// Beside a narrow list (Figma: Actions · Compact).
    private static var compactWidth: CGFloat { 46 }
    private static var standardActionHeight: CGFloat { 48 }
    /// Around the actions, as the system's bottom bar had them: 330 by 56.
    private static var horizontalInset: CGFloat { 5 }
    private static var verticalInset: CGFloat { 4 }
    /// The native tab bar's 62 pt capsule, including its 4 pt vertical inset.
    private static var tabBarHeight: CGFloat { 62 }
    private var actionHeight: CGFloat {
        matchesTabBarHeight || named ? Self.tabBarHeight - 2 * Self.verticalInset : Self.standardActionHeight
    }
    private var height: CGFloat { actionHeight + 2 * Self.verticalInset }
    static var standardHeight: CGFloat { standardActionHeight + 2 * verticalInset }
    /// The tab bar pill's centre over the bottom safe area's edge (iOS 26: the 62 pt pill
    /// ends 13 pt into the home indicator's band).
    private static var pillCenterOverSafeArea: CGFloat { 18 }

    /// `title` is what VoiceOver says; `name`, under the icon, is shorter where it has to be.
    private func action(
        _ title: LocalizedStringKey, name: LocalizedStringKey? = nil, _ icon: NimbraIcon, _ run: @escaping () -> Void
    ) -> some View {
        Button(action: run) { label(name ?? title, icon) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
    }

    private func label(_ name: LocalizedStringKey, _ icon: NimbraIcon, isMain: Bool = false) -> some View {
        VStack(spacing: 3) {
            Icon(icon, size: 22)
            if named {
                Text(name)
                    .nimbraText(.tab)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    // The bar keeps its height, as the tab bar does.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
        .foregroundStyle(isMain && named ? Color.accent : Color.textPrimary)
        .padding(.horizontal, 2)
        .frame(width: named ? nil : isCompact ? Self.compactWidth : Self.actionWidth, height: actionHeight)
        .frame(maxWidth: named ? .infinity : nil)
        .background { if isMain, named { Capsule().fill(Color.accent.opacity(0.12)) } }
        .contentShape(.capsule)
    }
}

extension ThreadActionBar where More == EmptyView {
    /// Without a ⋯ menu: the Duo's landscape reader, whose top bar has it.
    init(
        done: @escaping () -> Void, snooze: @escaping () -> Void, reply: @escaping () -> Void,
        replyAll: (() -> Void)?, forward: @escaping () -> Void, sitsOnTabBar: Bool
    ) {
        self.init(
            done: done, snooze: snooze, reply: reply, replyAll: replyAll, forward: forward, sitsOnTabBar: sitsOnTabBar
        ) { EmptyView() }
    }
}

extension EnvironmentValues {
    /// The thread is beside a narrow list (an iPhone Duo's open portrait): its actions
    /// take less room.
    @Entry var threadActionsAreCompact = false
    /// The full-width portrait reader replaces the native tab capsule at the same size.
    @Entry var threadActionsMatchTabBarHeight = false
    /// How much of the screen's leading side the actions stay clear of: they centre in
    /// what is left.
    @Entry var threadActionsLeading: CGFloat = 0
}
