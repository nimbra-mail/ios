import SwiftUI

/// The accounts Search can look in, under its field: All accounts, then one chip for each of
/// the Space's. Only with more than one of them.
struct SearchScopes: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let searched = app.searchedAccounts
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, isSelected: searched.count > 1)
                ForEach(app.spaceAccounts) { account in
                    chip(account, isSelected: searched == [account.id])
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func chip(_ account: Account?, isSelected: Bool) -> some View {
        Button {
            app.pickSearchAccount(account?.id)
        } label: {
            ScopeChip(account: account, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
