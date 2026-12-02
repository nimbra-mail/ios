import SwiftUI

/// Done, Snooze, Delete, Reply and Forward in one Liquid Glass capsule at the tab bar's
/// place (the tab bar slides away under it, `TabBarSlide`), as icons. Delete says what it
/// does: Move to trash, or Delete forever for a thread already in Trash.
struct ThreadActionBar: View {
    let done: () -> Void
    let snooze: () -> Void
    /// What Delete is called: Move to trash, or Delete forever.
    let trashTitle: LocalizedStringKey
    let trash: () -> Void
    let reply: () -> Void
    let forward: () -> Void
    /// Beside a narrow list (an iPhone Duo's open portrait): 46 pt actions.
    @Environment(\.threadActionsAreCompact) private var isCompact
    /// Kept clear of the screen's leading part (an iPhone Duo's thread alone in landscape).
    @Environment(\.threadActionsLeading) private var leading

    var body: some View {
        HStack(spacing: 0) {
            action("Done", .done, done)
            action("Snooze", .clock, snooze)
            action(trashTitle, .trash, trash)
            action("Reply", .reply, reply)
            action("Forward", .forward, forward)
        }
        .padding(.horizontal, Self.horizontalInset)
        .padding(.vertical, Self.verticalInset)
        .glassEffect(.regular.interactive(), in: .capsule)
        // Centred on the tab bar's pill, which sits lower than the safe area's edge; moved,
        // not padded, so the page's inset keeps the capsule's height and its last lines
        // clear it.
        .offset(y: Self.height / 2 - Self.pillCenterOverSafeArea)
        .frame(maxWidth: .infinity)
        .padding(.leading, leading)
    }

    /// Each action's width.
    private static let actionWidth: CGFloat = 64
    /// Beside a narrow list (Figma: Actions · Compact).
    private static let compactWidth: CGFloat = 46
    private static let actionHeight: CGFloat = 48
    /// Around the actions, as the system's bottom bar had them: 330 by 56.
    private static let horizontalInset: CGFloat = 5
    private static let verticalInset: CGFloat = 4
    private static var height: CGFloat { actionHeight + 2 * verticalInset }
    /// The tab bar pill's centre over the bottom safe area's edge (iOS 26: the 62 pt pill
    /// ends 13 pt into the home indicator's band).
    private static let pillCenterOverSafeArea: CGFloat = 18

    /// An icon only; its name is what VoiceOver says.
    private func action(_ title: LocalizedStringKey, _ icon: NimbraIcon, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Icon(icon, size: 22)
                .foregroundStyle(Color.textPrimary)
                .frame(width: isCompact ? Self.compactWidth : Self.actionWidth, height: Self.actionHeight)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}

extension EnvironmentValues {
    /// The thread is beside a narrow list (an iPhone Duo's open portrait): its actions
    /// take less room.
    @Entry var threadActionsAreCompact = false
    /// How much of the screen's leading side the actions stay clear of: they centre in
    /// what is left.
    @Entry var threadActionsLeading: CGFloat = 0
}
