import SwiftUI

/// Settings · Accounts · Edit: the accounts in order, with Mailboxes' own list. The iPhone,
/// whose bar has the folders in Mailboxes' place, orders them only here.
struct AccountOrderView: View {
    var body: some View {
        AccountOrderList(offersAdd: false)
            .contentMargins(.top, 4, for: .scrollContent)
            .background(Color.surfaceRaised)
            .navigationTitle(Text("Accounts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Accounts")
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

#Preview {
    let app = AppModel.sample()
    NavigationStack { AccountOrderView() }
        .environment(app)
}
