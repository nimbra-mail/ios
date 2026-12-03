import SwiftUI

/// 12 · Blocked senders: each account's blocked addresses with Unblock. Settings opens it
/// (pushed in its sheet).
struct BlockedSendersView: View {
    @Environment(AppModel.self) private var app
    /// The sender whose Unblock was tapped, until it is confirmed.
    @State private var unblocking: Unblocking?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                footnote(Text("Their mail goes straight to the Blocked label, marked read, and never notifies."))
                    .padding(.bottom, 6)
                ForEach(app.accounts) { account in
                    let blocked = app.blockedSenders[account.id] ?? []
                    if !blocked.isEmpty {
                        SectionHeader("\(account.name.uppercased())")
                        GroupCard {
                            ForEach(Array(blocked.enumerated()), id: \.element) { index, address in
                                BlockedSenderRow(address: address, divider: index > 0) {
                                    unblocking = Unblocking(address: address, account: account.id)
                                }
                            }
                        }
                    }
                }
                footnote(Text("To block someone, open their message and choose Block sender in the ⋯ menu."))
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 40)
        }
        .background(Color.surfaceRaised)
        .navigationTitle("Blocked senders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavTitle(title: Text("Blocked senders"))
            }
        }
        .task { await app.loadAllBlocked() }
        .alert("Unblock this sender?", isPresented: isUnblocking, presenting: unblocking) { sender in
            Button("Unblock") {
                Task { await app.unblock(sender.address, in: sender.account) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { sender in
            Text("Mail from \(Text(verbatim: sender.address)) comes to your inbox again and notifies. Mail already blocked stays in the Blocked label.")
        }
    }

    /// An address to unblock, in its account.
    private struct Unblocking {
        let address: String
        let account: Account.ID
    }

    private var isUnblocking: Binding<Bool> {
        Binding(get: { unblocking != nil }, set: { if !$0 { unblocking = nil } })
    }

    private func footnote(_ text: Text) -> some View {
        text
            .nimbraText(.footnote)
            .foregroundStyle(Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 2)
    }
}

#Preview {
    NavigationStack { BlockedSendersView() }
        .environment(AppModel.sample())
}
