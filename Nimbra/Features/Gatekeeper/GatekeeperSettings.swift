import SwiftUI

/// Settings › Privacy & Security › Gatekeeper: a switch for each account, off until the
/// person turns it on, and what it does.
struct GatekeeperSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            SectionHeader("\(String(localized: "Gatekeeper").uppercased())")
            GroupCard {
                ForEach(Array(app.accounts.enumerated()), id: \.element.id) { index, account in
                    row(account, divider: index > 0)
                }
            }
            GroupFootnote("The first mail from someone you don’t know waits in Gatekeeper until you accept or block them. It doesn’t show in your inbox or notify. Other mail apps still show it.")
            GroupFootnote("Each device has its own Gatekeeper: accept a sender on your phone and on your computer. A sender you block is blocked on all of them.")
        }
        .task(id: app.accounts.map(\.id)) { await app.loadGatekeeper() }
    }

    private func row(_ account: Account, divider: Bool) -> some View {
        let isOn = Binding {
            app.gatekeeperOn.contains(account.id)
        } set: { on in
            Task { await app.setGatekeeper(on, for: account.id) }
        }
        let title = Text(verbatim: account.name)
        return HStack(spacing: 12) {
            AccountAvatar(account: account, size: 28)
            title
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: isOn) { title }
                .labelsHidden()
                .tint(Color.accent)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .disabled(app.changingGatekeeper.contains(account.id))
        .accessibilityRepresentation { Toggle(isOn: isOn) { title } }
    }
}
