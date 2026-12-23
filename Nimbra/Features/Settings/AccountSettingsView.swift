import AuthenticationServices
import NimbraCore
import PhotosUI
import SwiftUI

/// 08 · Settings · Account: who it is and its picture (one to choose, kept on this iPhone),
/// its name and colour (as the Mac's account page), its signatures, the addresses it sends from, signing in again when its sign-in is gone
/// or its Microsoft photo needs it, Always Bcc, its notifications and folders, what it keeps
/// on this iPhone and clearing it, turning it off, and removing it from this iPhone. Turned
/// off, it has only what works without opening it.
struct AccountSettingsView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var confirmsRemove = false
    /// The picture picked in the photo picker, made into the account's.
    @State private var picked: PhotosPickerItem?
    /// The Name field: kept when it is done (Return, or leaving the field or the page).
    @State private var nickname = ""
    @FocusState private var namesAccount: Bool
    @State private var confirmsClear = false

    var body: some View {
        if let account = app.allAccounts.first(where: { $0.id == accountID }) {
            SettingsScreen(title: Text(verbatim: account.name)) {
                profile(account)
                // MARK: Spaces: only while there are Spaces.
                if app.hasSpaces { spaceGroup(account) }
                lookGroup(account)
                if !account.isOff {
                    signatureGroup(account)
                    addressesGroup(account)
                    InboxCategoriesGroup(account: account)
                    mailGroup(account)
                }
                if account.isOff {
                    EmptyView()
                } else if app.signedOut.contains(account.id) {
                    if let provider = account.provider {
                        signInAgainGroup(provider)
                    } else if account.kind == .imap || account.kind == .jmap {
                        ImapSignInAgain(account: account)
                    }
                } else if app.photosNotAllowed.contains(account.id), !app.chosenPictures.contains(account.id) {
                    microsoftPhotoGroup
                }
                storageGroup(account)
                Color.clear.frame(height: 8)
                offGroup(account)
                removeGroup(account)
            }
            .task { await app.loadSignatures(accountID) }
            .task { await app.loadStorage() }
            // What it signs and encrypts with, for Security's row.
            .task { if !account.isOff { await app.loadKeys(accountID) } }
            .onAppear { nickname = account.nickname }
            .onChange(of: namesAccount) { _, focused in
                if !focused { keepNickname() }
            }
            .onDisappear(perform: keepNickname)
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
            .alert(Text("Clear this account’s mail?"), isPresented: $confirmsClear) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) {
                    Task { await app.clearAccountMail(accountID) }
                }
            } message: {
                Text("Frees about \(storageSize(account)). Its mail stays on the server and downloads again as needed. The account stays signed in.")
            }
        }
    }

    /// The Space the account is in (18 · Spaces · Account): a pull-down of every Space.
    @ViewBuilder
    private func spaceGroup(_ account: Account) -> some View {
        let current = app.space(of: account.id)
        SectionHeader("SPACE")
        GroupCard {
            Menu {
                Picker(selection: Binding {
                    account.space
                } set: { picked in
                    Task { await app.setAccountSpace(account.id, to: picked) }
                }) {
                    ForEach(app.spaces, id: \.id) { space in
                        Label { Text(verbatim: space.name) } icon: { SpaceGlyph(space) }
                            .tag(space.id)
                    }
                } label: {
                    Text("Space", comment: "Settings › an account: the Space it is in.")
                }
            } label: {
                ListRow(Text("Space", comment: "Settings › an account: the Space it is in."), icon: .layers, divider: false) {
                    if let current {
                        HStack(spacing: 6) {
                            SpaceGlyph(current).foregroundStyle(SpaceTint(current.color).ink)
                            Text(verbatim: current.name)
                                .nimbraText(.subheadMedium)
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.leading, 6)
                        .padding(.trailing, 10)
                        .frame(minHeight: 28)
                        .background(SpaceTint(current.color).wash, in: .rect(cornerRadius: 9))
                    }
                    Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
        GroupFootnote(Text("Its mail shows only while this Space is open.", comment: "Settings › an account: under its Space."))
    }

    private func profile(_ account: Account) -> some View {
        VStack(spacing: 4) {
            AccountPictureButton(account: account, picked: $picked)
                .disabled(account.isOff)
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
            if !account.isOff {
                PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .compatible) {
                    ChoosePictureLabel()
                }
                .buttonStyle(.plain)
                .disabled(app.isChangingPicture)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
    }

    /// Name and Color, as the Mac's account page: what the account is called where accounts
    /// are listed, and the colour of what is selected while it is shown.
    @ViewBuilder
    private func lookGroup(_ account: Account) -> some View {
        SectionHeader("NAME")
        GroupCard {
            FieldRow("Name", divider: false) {
                TextField(text: $nickname, prompt: .fieldPrompt(verbatim: account.domain)) { Text("Name") }
                    .focused($namesAccount)
                    .submitLabel(.done)
                    .onSubmit(keepNickname)
                    .autocorrectionDisabled()
            }
        }
        GroupFootnote("Shown in Mailboxes and Settings instead of the domain. Never sent.")
        SectionHeader("COLOR")
        GroupCard {
            ColorSwatches(palette: app.palette, selection: account.color) { color in
                Task { await app.setAccountColor(account.id, color) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        GroupFootnote("Tints what is selected in Mailboxes while this account is shown.")
        SectionHeader("AVATAR COLOR")
        GroupCard { AvatarColorSwatches(address: account.email) }
        GroupFootnote("Behind your initials wherever there is no photo, on your mail too.")
    }

    /// Keeps what the Name field holds, once.
    private func keepNickname() {
        let typed = nickname
        Task {
            await app.setAccountNickname(accountID, typed)
            if let kept = app.allAccounts.first(where: { $0.id == accountID })?.nickname, !namesAccount { nickname = kept }
        }
    }

    /// Storage, as the Mac's account page: what it takes on this iPhone, and clearing it.
    @ViewBuilder
    private func storageGroup(_ account: Account) -> some View {
        SectionHeader("STORAGE")
        GroupCard {
            ListRow(Text("On this iPhone"), icon: .archive, divider: false) {
                ListRowValue(Text(verbatim: storageSize(account)))
            }
            .accessibilityElement(children: .combine)
            Button { confirmsClear = true } label: {
                ListRow(Text("Clear this account’s mail"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose)
            }
            .buttonStyle(.plain)
            .disabled(app.clearingAccounts.contains(account.id) || app.signedOut.contains(account.id))
        }
        GroupFootnote("Its mail stays on the server and downloads again as needed. The account stays signed in.")
    }

    /// What the account takes on this iPhone, as Files says sizes ("48.3 MB").
    private func storageSize(_ account: Account) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: app.accountStorage[account.id] ?? 0), countStyle: .file)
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
                ListRow(Text("New signature"), icon: .plus, titleColor: .accent, divider: !signatures.isEmpty)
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

    /// Mail (19 · Security · Account · Scrolled): Always Bcc, its notifications, the folders
    /// it uses, what it signs and encrypts with and, for Microsoft, the mailboxes shared with it.
    @ViewBuilder
    private func mailGroup(_ account: Account) -> some View {
        SectionHeader("MAIL")
        GroupCard {
            AlwaysBccRow(account: account, divider: false)
            SettingsToggleRow(title: Text("Mute notifications"), icon: .bellOff, isOn: Binding {
                account.isMuted
            } set: { muted in
                Task { await app.setNotifies(!muted, for: account.id) }
            })
            NavigationLink(value: SettingsRoute.security(account.id)) {
                ListRow(Text("Security"), icon: .shield) {
                    if let scheme = app.accountKeys[account.id]?.security.scheme { ListRowValue(Text(verbatim: scheme.name)) }
                    ListRowChevron()
                }
            }
            .buttonStyle(.plain)
            NavigationLink(value: SettingsRoute.roleFolders(account.id)) {
                ListRow(Text("Mailbox behaviors"), icon: .folder) { ListRowChevron() }
            }
            .buttonStyle(.plain)
            if account.kind == .microsoft {
                NavigationLink(value: SettingsRoute.sharedMailboxes(account.id)) {
                    ListRow(Text("Shared mailboxes"), icon: .users) {
                        if !account.sharedMailboxes.isEmpty { ListRowValue(Text(account.sharedMailboxes.count, format: .number)) }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Turning it off (19 · Security · Account · Scrolled), or on again. The last account on
    /// stays on, and says so.
    @ViewBuilder
    private func offGroup(_ account: Account) -> some View {
        let canSwitch = account.isOff || app.canTurnOff(account.id)
        GroupCard {
            Button {
                Task {
                    if account.isOff { await app.turnAccountOn(account.id) } else { await app.turnAccountOff(account.id) }
                }
            } label: {
                ListRow(
                    account.isOff ? Text("Turn on this account") : Text("Turn off this account"), icon: .power,
                    titleColor: canSwitch ? .textPrimary : .textFaint, iconColor: canSwitch ? .accent : .textFaint, divider: false
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSwitch || app.switchingAccounts.contains(account.id))
        }
        if account.isOff {
            GroupFootnote("Nimbra isn’t checking this account. Its sign-in and mail are still on this iPhone.")
        } else if canSwitch {
            GroupFootnote("Nimbra stops checking it and leaves it out of your inboxes. Its sign-in and mail stay on this iPhone.")
        } else {
            GroupFootnote("At least one account stays on")
        }
    }

    @ViewBuilder
    private func signInAgainGroup(_ provider: OAuthProvider) -> some View {
        GroupCard {
            Button {
                Task { await app.signIn(with: provider, again: accountID, authenticate: webAuthenticationSession.authenticator) }
            } label: {
                ListRow(Text("Sign in again"), icon: .reload, titleColor: .accent, divider: false)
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
                ListRow(Text("Sign in again"), icon: .reload, titleColor: .accent)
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
            .foregroundStyle(Color.accent)
    }
}
