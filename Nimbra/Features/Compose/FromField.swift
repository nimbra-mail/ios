import SwiftUI

/// From: the address the message is sent from (its account's, or one of its aliases),
/// with the account's photo once picking, and the menu of accounts and their aliases
/// (13 · Compose · From, 13 · Compose · From · Aliases). Picking one changes only this
/// message.
struct FromField: View {
    let account: Account?
    /// The alias it is from; nil for the account's own address.
    let alias: Account.Alias?
    let isPicking: Bool
    /// The message, for what it asks to be signed or encrypted with, at the end of the row.
    let composer: Composer
    let pick: () -> Void

    var body: some View {
        ComposeField(label: "From", tap: pick) {
            HStack(spacing: 8) {
                picker
                if composer.showsProtection {
                    Spacer(minLength: 0)
                    ProtectionMenu(composer: composer).layoutPriority(1)
                }
            }
        }
    }

    private var picker: some View {
        Button(action: pick) {
            HStack(spacing: isPicking ? 6 : 4) {
                if isPicking, let account {
                    AccountAvatar(account: account, size: 20)
                }
                Text(verbatim: address)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Icon(.down, size: 14)
                    .foregroundStyle(Color.textTertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("From"))
        .accessibilityValue(Text(verbatim: address))
        .accessibilityHint(Text("Picks the address it is sent from"))
    }

    private var address: String {
        alias?.address ?? account?.email ?? ""
    }
}

/// The accounts to send from, as Account Rows in a raised card, each account's aliases
/// under it (no photo, lined up with its name), and Edit addresses… at the end.
struct FromMenu: View {
    let accounts: [Account]
    let selected: Account.ID
    /// The alias picked; nil for the selected account's own address.
    let selectedAlias: Account.Alias?
    let pick: (Account.ID, Account.Alias?) -> Void
    let editAddresses: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                Button {
                    pick(account.id, nil)
                } label: {
                    PersonRow(
                        person: account.person,
                        title: Text(verbatim: account.shortName),
                        subtitle: account.email,
                        isChecked: account.id == selected && selectedAlias == nil,
                        divider: index > 0,
                        account: account
                    )
                    .padding(.horizontal, 16)
                }
                .buttonStyle(.plain)
                ForEach(account.aliases, id: \.address) { alias in
                    Button {
                        pick(account.id, alias)
                    } label: {
                        AliasRow(alias: alias, isChecked: account.id == selected && selectedAlias?.address == alias.address)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button(action: editAddresses) {
                ListRow(Text("Edit addresses…"), icon: .settings, iconSlot: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .background(Color.surfaceRaised, in: .rect(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.borderSubtle))
        .shadow(color: .black.opacity(0.28), radius: 20, y: 16)
    }
}

/// An alias in the From menu: its address and the name it is sent with, without a photo,
/// lined up with the account names above it.
private struct AliasRow: View {
    let alias: Account.Alias
    let isChecked: Bool

    /// The avatar's width and the gap after it, so the address starts with the names.
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 40

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: alias.address)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                if !alias.name.isEmpty {
                    Text(verbatim: alias.name)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isChecked {
                Icon(.check, size: 20)
                    .foregroundStyle(Color.accent)
            }
        }
        .padding(.leading, 16 + indent)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }
}

private extension Account {
    /// What the account is called in the menu: its domain without the ending ("Riangle").
    var shortName: String {
        let first = name.split(separator: ".").first.map(String.init) ?? name
        return first.prefix(1).uppercased() + first.dropFirst()
    }
}
