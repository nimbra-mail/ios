import SwiftUI

/// An account's avatar: its profile photo when it has one, over its initials on its tone
/// (`AvatarView`). The photo is decoded once, when it arrives (`AppModel.accountPhotos`).
struct AccountAvatar: View {
    let account: Account
    var size: CGFloat = 28
    var initialsSize: CGFloat?
    /// The letters of what the account is called ("Home 1" is H1) rather than its address's:
    /// where one's own accounts are side by side, those are often all the same.
    var isNamed = false
    @Environment(AppModel.self) private var app

    var body: some View {
        AvatarView(person: person, image: app.accountPhotos[account.id], size: size, initialsSize: initialsSize)
    }

    private var person: Person {
        let person = account.person
        return isNamed && !account.nickname.isEmpty ? Person(name: account.nickname, email: person.email, tone: person.tone) : person
    }
}
