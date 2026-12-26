import SwiftUI

/// A row of the Scheduled list: it opens its message in Compose, with what can be done to it
/// in its menu and as VoiceOver's actions. While one of those runs it takes no other.
struct ScheduledLink: View {
    let item: ScheduledItem
    let changeTime: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let isChanging = app.changingScheduled.contains(item.id)
        Button {
            Task { await app.openScheduled(item) }
        } label: {
            ScheduledRow(item: item, preview: app.scheduledPreviews[item.id])
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !isChanging {
                Button(action: sendNow) {
                    Label { Text("Send now") } icon: { Icon(.send) }
                }
                Button(action: changeTime) {
                    Label { Text("Change time") } icon: { Icon(.clock) }
                }
                // Not a destructive one: the message stays in Drafts.
                Button(action: cancel) {
                    Label { Text("Cancel schedule") } icon: { Icon(.x) }
                }
            }
        }
        .accessibilityActions {
            if !isChanging {
                Button("Send now", action: sendNow)
                Button("Change time", action: changeTime)
                Button("Cancel schedule", action: cancel)
            }
        }
        .disabled(isChanging)
        .opacity(isChanging ? 0.5 : 1)
    }

    private func sendNow() {
        Task { await app.sendScheduledNow(item) }
    }

    private func cancel() {
        Task { await app.cancelScheduled(item.send, account: item.account) }
    }
}
