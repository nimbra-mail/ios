import SwiftUI

/// The kit's iOS/Scope Chip: where Search looks. An account by its picture and address, or
/// every account (nil).
struct ScopeChip: View {
    let account: Account?
    let isSelected: Bool

    private static let slot: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            if let account {
                AccountAvatar(account: account, size: Self.slot, initialsSize: 10.5)
            } else {
                Icon(.mail, size: 15)
                    .foregroundStyle(isSelected ? Color.accent : Color.textSecondary)
                    .frame(width: Self.slot, height: Self.slot)
                    .background(Color.surfaceHover, in: .circle)
            }
            (account.map { Text(verbatim: $0.email) } ?? Text("All accounts"))
                .nimbraText(.subheadMedium)
                .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                .lineLimit(1)
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background(isSelected ? Color.surfaceSelected : Color.surfaceHover, in: .capsule)
        .overlay(Capsule().strokeBorder(isSelected ? Color.accent : Color.borderSubtle))
        .contentShape(.capsule)
        .animation(.smooth, value: isSelected)
    }
}
