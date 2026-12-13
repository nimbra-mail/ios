import AuthenticationServices
import SwiftUI

/// Empty Trash or Empty Spam, at the top of the bin's list: everything in it is deleted
/// from the server for good, every account's under its every-account list. Asked first.
struct EmptyBinButton: View {
    let key: ListingKey
    @Binding var emptying: ListingKey?

    var body: some View {
        GroupCard {
            GroupRow(icon: .trash, iconColor: .accentRose, title: title.foregroundStyle(Color.accentRose), divider: false) {
                EmptyView()
            } action: {
                emptying = key
            }
        }
    }

    private var title: Text {
        key.mailbox == .spam ? Text("Empty Spam") : Text("Empty Trash")
    }
}

extension View {
    /// Empty Trash or Spam as the Mac asks it: a destructive confirmation first, then, when
    /// a Gmail account needs its full mail access, the ask for it (Google's page), after
    /// which the bin is emptied. `key` is the bin's list; set it to start.
    func emptiesBin(_ key: Binding<ListingKey?>) -> some View {
        modifier(EmptyBinAlerts(key: key))
    }
}

private struct EmptyBinAlerts: ViewModifier {
    @Binding var key: ListingKey?
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    /// The bin waiting for an account's full mail access, and that account.
    @State private var needsAccess: (key: ListingKey, account: Account.ID)?

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: isPresent, presenting: key) { key in
                Button(role: .destructive) { empty(key) } label: {
                    key.mailbox == .spam ? Text("Empty Spam") : Text("Empty Trash")
                }
                Button("Cancel", role: .cancel) {}
            } message: { key in
                message(key)
            }
            .alert("One more permission", isPresented: needsAccessShown) {
                Button("Continue") {
                    guard let needsAccess else { return }
                    Task {
                        guard await app.grantFullAccess(to: needsAccess.account, authenticate: webAuthenticationSession.authenticator) else { return }
                        empty(needsAccess.key)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Deleting for good needs Google’s full mail access, which Nimbra does not ask for until it is needed. Nothing is deleted until you allow it.")
            }
    }

    private var title: Text {
        key?.mailbox == .spam ? Text("Empty Spam?") : Text("Empty Trash?")
    }

    private func message(_ key: ListingKey) -> Text {
        let accounts = app.binAccounts(key).count
        switch (key.mailbox == .spam, accounts > 1) {
        case (true, false): return Text("Everything in Spam is deleted from the server for good. This can’t be undone.")
        case (true, true): return Text("Everything in Spam is deleted from the server for good, in all \(accounts) accounts. This can’t be undone.")
        case (false, false): return Text("Everything in Trash is deleted from the server for good. This can’t be undone.")
        case (false, true): return Text("Everything in Trash is deleted from the server for good, in all \(accounts) accounts. This can’t be undone.")
        }
    }

    private func empty(_ key: ListingKey) {
        Task {
            if case .needsFullAccess(let account) = await app.emptyBin(key) { needsAccess = (key, account) }
        }
    }

    private var isPresent: Binding<Bool> {
        Binding(get: { key != nil }, set: { if !$0 { key = nil } })
    }

    private var needsAccessShown: Binding<Bool> {
        Binding(get: { needsAccess != nil }, set: { if !$0 { needsAccess = nil } })
    }
}
