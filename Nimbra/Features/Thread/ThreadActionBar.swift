import SwiftUI

/// Done, Snooze, Delete, Reply and Forward in the thread's bottom bar, whose Liquid Glass
/// capsule is the system's (a `.bottomBar` toolbar item), as icons. Delete
/// says what it does: Move to trash, or Delete forever for a thread already in Trash.
struct ThreadActionBar: View {
    let done: () -> Void
    let snooze: () -> Void
    /// What Delete is called: Move to trash, or Delete forever.
    let trashTitle: LocalizedStringKey
    let trash: () -> Void
    let reply: () -> Void
    let forward: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            action("Done", .done, done)
            action("Snooze", .clock, snooze)
            action(trashTitle, .trash, trash)
            action("Reply", .reply, reply)
            action("Forward", .forward, forward)
        }
    }

    /// Each action's width: the toolbar sizes its item to fit, and does not stretch it.
    private static let actionWidth: CGFloat = 64

    /// An icon only; its name is what VoiceOver says.
    private func action(_ title: LocalizedStringKey, _ icon: NimbraIcon, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Icon(icon, size: 22)
                .foregroundStyle(Color.textPrimary)
                .frame(width: Self.actionWidth, height: 48)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}
