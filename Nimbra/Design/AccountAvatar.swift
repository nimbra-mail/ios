import SwiftUI

/// An account's avatar: its profile photo when it has one, over its initials on its tone
/// (`AvatarView`). The photo is decoded once, when it arrives (`AppModel.accountPhotos`).
struct AccountAvatar: View {
    let account: Account
    var size: CGFloat = 28
    var initialsSize: CGFloat?
    @Environment(AppModel.self) private var app

    var body: some View {
        AvatarView(person: account.person, image: app.accountPhotos[account.id], size: size, initialsSize: initialsSize)
    }
}
