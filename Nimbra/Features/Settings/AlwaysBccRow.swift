import SwiftUI

/// The row that opens Always Bcc: how many addresses get a copy of what the account sends.
struct AlwaysBccRow: View {
    let account: Account
    var divider = true

    var body: some View {
        NavigationLink(value: SettingsRoute.alwaysBcc(account.id)) {
            ListRow(Text("Always Bcc"), icon: .mail, divider: divider) {
                ListRowValue(account.alwaysBcc.isEmpty ? Text("Off") : Text("\(account.alwaysBcc.count) addresses"))
                ListRowChevron()
            }
        }
        .buttonStyle(.plain)
    }
}
