import AuthenticationServices
import NimbraCore
import PhotosUI
import SwiftUI

/// 08 · Settings · Account: who it is and its picture (one to choose, kept on this iPhone),
/// its signatures, the addresses it sends from, signing in again when its sign-in is gone
/// or its Microsoft photo needs it, and removing it from this iPhone.
struct AccountSettingsView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var confirmsRemove = false
    /// The picture picked in the photo picker, made into the account's.
    @State private var picked: PhotosPickerItem?

    var body: some View {
        if let account = app.accounts.first(where: { $0.id == accountID }) {
            SettingsScreen(title: Text(verbatim: account.name)) {
                profile(account)
                signatureGroup(account)
                addressesGroup(account)
                if app.signedOut.contains(account.id) {
                    if let provider = account.provider {
                        signInAgainGroup(provider)
                    } else if account.kind == .imap || account.kind == .jmap {
                        ImapSignInAgain(account: account)
                    }
                } else if app.photosNotAllowed.contains(account.id), !app.chosenPictures.contains(account.id) {
                    microsoftPhotoGroup
                }
                Color.clear.frame(height: 8)
                removeGroup(account)
            }
            .task { await app.loadSignatures(accountID) }
            .task(id: picked) {
                guard let item = picked else { return }
                picked = nil
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    app.alert = .invalid(String(localized: "Nimbra could not open that file. Choose another picture."))
                    return
                }
                await app.chooseAccountPicture(accountID, data: data)
            }
            .alert(Text("Remove \(account.email)?"), isPresented: $confirmsRemove) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    Task {
                        if await app.removeAccountInSettings(accountID) { dismiss() }
                    }
                }
            } message: {
                Text("Nimbra signs out of it and deletes its mail from this iPhone. Its mail on the server, and your other accounts, stay as they are.")
            }
        }
    }

    private func profile(_ account: Account) -> some View {
        VStack(spacing: 4) {
            AccountPictureButton(account: account, picked: $picked)
                .padding(.bottom, 6)
            VStack(spacing: 4) {
                Text(verbatim: account.person.name)
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                Text("\(account.email) · \(Text(account.providerLabel))")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .accessibilityElement(children: .combine)
            PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .compatible) {
                ChoosePictureLabel()
            }
            .buttonStyle(.plain)
            .disabled(app.isChangingPicture)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func signatureGroup(_ account: Account) -> some View {
        let signatures = app.signatures[account.id] ?? []
        SectionHeader("SIGNATURES")
        GroupCard {
            ForEach(Array(signatures.enumerated()), id: \.element.id) { index, signature in
                NavigationLink(value: SettingsRoute.signature(account: account.id, id: signature.id)) {
                    ListRow(signature.displayName, icon: .pen, divider: index > 0) {
                        if signature.isDefault { ListRowValue(Text("Default")) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: SettingsRoute.signature(account: account.id, id: nil)) {
                ListRow(Text("New signature"), icon: .plus, titleColor: .accentColor, divider: !signatures.isEmpty)
            }
            .buttonStyle(.plain)
        }
        GroupFootnote("New messages, replies and forwards from this account start with the default.")
    }

    /// Addresses: the ones the account sends from (08 · Settings · Account · Send as).
    private func addressesGroup(_ account: Account) -> some View {
        GroupCard {
            NavigationLink(value: SettingsRoute.addresses(account.id)) {
                ListRow(Text("Addresses"), icon: .mail, divider: false) {
                    ListRowValue(Text(verbatim: account.addresses.count.formatted()))
                    ListRowChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func signInAgainGroup(_ provider: OAuthProvider) -> some View {
        GroupCard {
            Button {
                Task { await app.signIn(with: provider, again: accountID, authenticate: webAuthenticationSession.authenticator) }
            } label: {
                ListRow(Text("Sign in again"), icon: .reload, titleColor: .accentColor, divider: false)
            }
            .buttonStyle(.plain)
            .disabled(app.isSigningIn)
        }
        GroupFootnote(provider == .google
            ? "Google ended this account’s sign-in. Nimbra opens Google to sign in again."
            : "Microsoft ended this account’s sign-in. Nimbra opens Microsoft to sign in again.")
    }

    /// A Microsoft sign-in from before Nimbra asked for the photo: signing in again shares it.
    private var microsoftPhotoGroup: some View {
        GroupCard {
            FactRow(
                icon: .user, title: Text("Show your Microsoft photo"),
                detail: Text("Sign in again so Microsoft shares it. Until then, you can choose a picture of your own."), divider: false
            )
            Button {
                Task {
                    await app.signIn(with: .microsoft, again: accountID, authenticate: webAuthenticationSession.authenticator)
                    await app.askAccountPhoto(accountID)
                }
            } label: {
                ListRow(Text("Sign in again"), icon: .reload, titleColor: .accentColor)
            }
            .buttonStyle(.plain)
            .disabled(app.isSigningIn)
        }
    }

    @ViewBuilder
    private func removeGroup(_ account: Account) -> some View {
        GroupCard {
            Button { confirmsRemove = true } label: {
                ListRow(Text("Remove account"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose, divider: false)
            }
            .buttonStyle(.plain)
        }
        GroupFootnote("Mail kept on this iPhone for this account is deleted. It stays on the server.")
    }
}

/// "Choose a picture", in the accent, under the account's address.
private struct ChoosePictureLabel: View {
    var body: some View {
        Text("Choose a picture")
            .nimbraText(.subhead)
            .foregroundStyle(Color.accentColor)
    }
}
