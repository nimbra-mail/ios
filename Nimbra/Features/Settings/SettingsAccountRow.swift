import SwiftUI

/// The kit's Account Row in Settings: the photo (28), name and address, its colour's dot,
/// and the chevron.
/// The account new messages come from is set in Composing, as on the Mac.
struct SettingsAccountRow: View {
    let account: Account
    let divider: Bool

    var body: some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: account.name)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: account.email)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            AccountColorDot(account: account)
            if account.isOff { ListRowValue(Text("Off")) }
            ListRowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .accessibilityElement(children: .combine)
    }
}
