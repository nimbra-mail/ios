import PhotosUI
import SwiftUI

/// 08 · Settings · Account's picture: the account's round avatar, which opens the photo
/// picker to choose a picture (kept on this iPhone, never sent anywhere), with a badge at
/// its corner: × to remove a chosen picture, else the provider's logo. The picker runs out
/// of the app's process, so no access to the photo library is asked for.
struct AccountPictureButton: View {
    let account: Account
    @Binding var picked: PhotosPickerItem?
    @Environment(AppModel.self) private var app

    static let size: CGFloat = 64
    /// The kit's badge: 24 pt, its 2 pt ring the sheet's own color.
    static let badge: CGFloat = 24

    var body: some View {
        PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .compatible) {
            AccountAvatar(account: account, size: Self.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Choose a picture"))
        .disabled(app.isChangingPicture)
        .overlay(alignment: .bottomTrailing) {
            badge
                .offset(x: 4, y: 4)
        }
    }

    @ViewBuilder
    private var badge: some View {
        if app.chosenPictures.contains(account.id) {
            Button {
                Task { await app.removeAccountPicture(account.id) }
            } label: {
                badgeCircle { Icon(.x, size: 12).foregroundStyle(Color.textPrimary) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove picture"))
            .disabled(app.isChangingPicture)
        } else if let provider = account.provider {
            badgeCircle {
                switch provider {
                case .google: Image(.logoGoogle).resizable().frame(width: 14, height: 14)
                case .microsoft: MicrosoftLogo(size: 14)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func badgeCircle(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: Self.badge, height: Self.badge)
            .background(Color.surfaceHover, in: .circle)
            .background(Color.surfaceRaised, in: .circle)
            .overlay(Circle().strokeBorder(Color.surfaceRaised, lineWidth: 2))
            .contentShape(.circle)
    }
}
