import SwiftUI

/// 08 · Settings as a page sheet, opened from the account photo in Inbox: its screens are
/// pushed inside it. It shows its own alerts (the root's cannot show over it).
struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @State private var path: [SettingsRoute] = SettingsSheet.pathAtLaunch

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            SettingsView()
                .navigationDestination(for: SettingsRoute.self) { route in
                    switch route {
                    case .account(let id): AccountSettingsView(accountID: id)
                    case .signature(let account, let id): SignatureEditorView(accountID: account, signatureID: id)
                    case .addresses(let id): AddressesView(accountID: id)
                    case .newAddress(let id): NewAddressView(accountID: id)
                    case .address(let id, let address): AddressView(accountID: id, address: address)
                    case .alwaysBcc(let id): AlwaysBccView(accountID: id)
                    case .roleFolders(let id): RoleFoldersView(accountID: id)
                    case .sharedMailboxes(let id): SharedMailboxesView(accountID: id)
                    case .notifications: NotificationSettingsView()
                    case .spaces: SpacesSettingsView()
                    case .blockedSenders: BlockedSendersView()
                    case .appearance: AppearanceSettingsView()
                    case .profilePictures: ProfilePicturesView()
                    case .imagesFrom: ImagesFromView()
                    case .privacy: PrivacySettingsView()
                    case .about: AboutView()
                    }
                }
        }
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .task {
            app.systemContacts.refreshAccess()
            await app.loadPreferences()
            await app.loadAvatarSources()
            await app.loadAllBlocked()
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
