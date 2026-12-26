import SwiftUI

/// Gatekeeper: who writes to the inbox `key` for the first time. Tapping a mail opens it, with
/// the question above it; the two buttons on a row answer without opening it.
struct GatekeeperView: View {
    let key: ListingKey?
    @Environment(AppModel.self) private var app
    @Environment(\.gatekeeper) private var gatekeeper
    /// The inboxes were looked through for this visit.
    @State private var checked = false

    var body: some View {
        let waiting = app.waitingMail(in: key)
        ScrollView {
            if waiting.isEmpty {
                empty
                    .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("These people are writing to you for the first time. Accept them, and their mail goes to your inbox.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                    LazyVStack(spacing: 0) {
                        ForEach(waiting) { thread in
                            GatekeeperRow(thread: thread) { accept in gatekeeper?.answer(thread.id, accept, app) }
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .animation(.smooth(duration: 0.3), value: waiting.map(\.id))
        .pullToRefresh {
            let before = Set(app.waitingMail(in: key).map(\.id))
            await app.checkWaitingMail()
            return app.waitingMail(in: key).count { !before.contains($0.id) }
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrolledBarBlur()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bgList.ignoresSafeArea())
        .navigationTitle("Gatekeeper")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !checked else { return }
            checked = true
            await app.checkWaitingMail()
        }
    }

    /// Everyone was answered, here or on another device.
    private var empty: some View {
        VStack(spacing: 6) {
            Text("Nobody is waiting")
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text("Mail from people you don’t know waits here for your answer.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textTertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { GatekeeperView(key: .allInboxes) }
        .environment(AppModel.sample(gatekeeper: true))
}
