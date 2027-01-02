import SwiftUI

/// 08 · Settings as a page sheet, opened from the account photo in Inbox: its screens are
/// pushed inside it. A swipe down closes it, so it has no Close. It shows its own alerts (the
/// root's cannot show over it).
struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [SettingsRoute] = SettingsSheet.pathAtLaunch

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            SettingsView()
                .navigationDestination(for: SettingsRoute.self) { route in
                    SettingsPage(route: route)
                }
        }
        .environment(\.closeSettings, dismiss)
        .environment(\.openSettingsPage, OpenSettingsPage(path: $path))
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        // The window's toast is behind this sheet: what its own pages say (Filter deleted, an
        // account moved, with their Undo) shows here instead.
        .overlay(alignment: .bottom) {
            if let toast = app.settingsToast {
                ToastView(toast: toast) { action in Task { await app.run(action) } }
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: app.settingsToast)
        .task {
            app.systemContacts.refreshAccess()
            await app.loadPreferences()
            await app.loadAvatarSources()
            await app.loadAllBlocked()
            await app.loadAllFilters()
            await app.loadKeyBook()
        }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }

    private static var pathAtLaunch: [SettingsRoute] {
        #if DEBUG
        SettingsRoute.atLaunch
        #else
        []
        #endif
    }
}

extension EnvironmentValues {
    /// Closes Settings from a page inside it, whose own `dismiss` goes back.
    @Entry var closeSettings: DismissAction?
}

/// The screen of a route.
struct SettingsPage: View {
    let route: SettingsRoute

    var body: some View {
        switch route {
        case .account(let id): AccountSettingsView(accountID: id)
        case .signature(let account, let id): SignatureEditorView(accountID: account, signatureID: id)
        case .addresses(let id): AddressesView(accountID: id)
        case .newAddress(let id): NewAddressView(accountID: id)
        case .address(let id, let address): AddressView(accountID: id, address: address)
        case .alwaysBcc(let id): AlwaysBccView(accountID: id)
        case .roleFolders(let id): RoleFoldersView(accountID: id)
        case .sharedMailboxes(let id): SharedMailboxesView(accountID: id)
        case .security(let id): SecurityView(accountID: id)
        case .accountKey(let id): AccountKeyView(accountID: id)
        case .backUpKey(let id): BackUpKeyView(accountID: id)
        case .importKey(let id): ImportKeyView(kind: .key(id))
        case .importCertificate(let id): ImportKeyView(kind: .certificate(id))
        case .keys: KeysView()
        case .key(let fingerprint): KeyView(fingerprint: fingerprint)
        case .importPublicKey: ImportKeyView(kind: .publicKeys)
        case .notifications: NotificationSettingsView()
        case .accounts: AccountsSettingsView()
        case .space(let id): SpaceSettingsView(spaceID: id)
        case .lists: ListSettingsView()
        case .reading: ReadingSettingsView()
        case .composing: ComposingSettingsView()
        case .sorting: SortingSettingsView()
        case .filters: FiltersView()
        case .filter(let account, let filter): FilterPage(accountID: account, filterID: filter)
        case .caughtMail(let account, let query, let count): CaughtMailView(accountID: account, query: query, count: count)
        case .blockedSenders: BlockedSendersView()
        case .appearance: AppearanceSettingsView()
        case .profilePictures: ProfilePicturesView()
        case .imagesFrom: ImagesFromView()
        case .starredSenders: StarredSendersView()
        case .privacy: PrivacySettingsView()
        case .about: AboutView()
        }
    }
}

/// One page of Settings in a sheet of its own, over the screen that needs it (Compare
/// fingerprint and Security, from a message): what it pushes opens inside it, and it shows its
/// own alerts.
struct SettingsPageSheet: View {
    let route: SettingsRoute
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            SettingsPage(route: route)
                .navigationDestination(for: SettingsRoute.self) { SettingsPage(route: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(role: .close) { dismiss() }
                    }
                }
        }
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }
}
