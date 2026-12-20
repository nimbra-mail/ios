import NimbraCore
import SwiftUI

/// 18 · Spaces · Empty: a Space with no account yet. Its glyph in its colour, "Make Work
/// yours.", what a Space is, then Add account (the new account joins it) or another Space's
/// account to move here, the first few then Show all. A move opens the Space on that account.
struct EmptySpaceView: View {
    let space: NimbraCore.Space
    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    /// How many accounts to move are listed before Show all (Figma: 3).
    private static let firstFew = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            hero
            overline(Text("Add an account", comment: "Spaces: an empty Space's overline over Add account, upper-cased in the app."))
            PrimaryButton("Add account") { app.addingAccount = .providers }
            if !movable.isEmpty {
                overline(Text("Or move one here", comment: "Spaces: an empty Space's overline over other Spaces' accounts, upper-cased in the app."))
                GroupCard {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, account in
                        moveRow(account, divider: index > 0)
                    }
                    if !showsAll, movable.count > Self.firstFew {
                        Button {
                            withAnimation(.smooth(duration: 0.25)) { showsAll = true }
                        } label: {
                            HStack(spacing: 6) {
                                Text("Show all \(movable.count)", comment: "Spaces: an empty Space's list of accounts to move here, cut short.")
                                    .nimbraText(.subhead)
                                    .foregroundStyle(Color.accent)
                                Icon(.down, size: 16).foregroundStyle(Color.accent)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(.rect)
                            .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Parts

    private var hero: some View {
        let tint = SpaceTint(space.color)
        return VStack(spacing: 0) {
            SpaceGlyph(space, size: 32)
                .foregroundStyle(tint.ink)
                .frame(width: 72, height: 72)
                .background(tint.wash, in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(tint.color.opacity(0.35)))
                .background {
                    // The glow around the tile.
                    Circle()
                        .fill(tint.color.opacity(0.35))
                        .frame(width: 120, height: 120)
                        .blur(radius: 30)
                }
                .accessibilityHidden(true)
            Text("Make \(space.name) yours.", comment: "Spaces: an empty Space's title. The name is the Space's.")
                .nimbraText(.subject)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            Text("A Space has its own inbox, search and From menu, apart from your other Spaces. Add an account or move one here.", comment: "Spaces: under an empty Space's title.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    /// An overline over a group, upper-cased as the kit's Section Header.
    private func overline(_ text: Text) -> some View {
        text
            .textCase(.uppercase)
            .nimbraText(.overline)
            .foregroundStyle(Color.textFaint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private func moveRow(_ account: Account, divider: Bool) -> some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account, size: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: account.email)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let from = app.space(of: account.id) { SpacePill(space: from) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                let (moved, into) = (account.id, space.id)
                Task { await app.setAccountSpace(moved, to: into) }
            } label: {
                Text("Move here", comment: "Spaces: moves an account into the empty Space shown.")
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.accent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.surfaceHover, in: .capsule)
                    .overlay(Capsule().strokeBorder(Color.borderSubtle))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Move \(account.email) to \(space.name)", comment: "Spaces: VoiceOver on Move here: the account, then the Space shown."))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }

    // MARK: State

    /// The other Spaces' accounts, in the Spaces' order.
    private var movable: [Account] {
        app.spaces.filter { $0.id != space.id }.flatMap { app.accounts(in: $0) }
    }

    private var shown: [Account] {
        showsAll ? movable : Array(movable.prefix(Self.firstFew))
    }
}
