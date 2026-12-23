import NimbraCore
import SwiftUI

/// A person's avatar with their picture from the sources in Settings once it is found
/// (`SenderPictures`): asked for while it is on screen, at the size it is drawn.
/// `authenticity` is what the mail it stands for says, passed on as it is.
struct SenderAvatar: View {
    let person: Person
    var authenticity: Authenticity = .unknown
    /// The account's own copy of what the user wrote (Sent, Drafts, `Message.ownCopy`): the
    /// user's picture with no check.
    var ownCopy = false
    var size: CGFloat = 40
    /// Its own slot, so another sender's picture arriving does not redraw it.
    @State private var picture = SenderPictureSlot()
    @State private var isOnScreen = false
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        AvatarView(person: person, image: picture.image, size: size, colorAddress: colorAddress)
            .onAppear {
                isOnScreen = true
                show(key)
            }
            .onDisappear {
                isOnScreen = false
                if let key { app.pictures.hide(key, in: picture) }
            }
            .onChange(of: key) { old, new in
                guard isOnScreen else { return }
                if let old { app.pictures.hide(old, in: picture) }
                show(new)
            }
    }

    private func show(_ key: SenderPictureKey?) {
        if let key {
            app.pictures.show(key, in: picture)
        } else {
            picture.image = nil
        }
    }

    private var colorAddress: String {
        app.avatarColorAddress(person.email, vouched: ownCopy || authenticity == .pass)
    }

    private var key: SenderPictureKey? {
        SenderPictureKey(person: person, authenticity: authenticity, ownCopy: ownCopy, points: size, scale: displayScale)
    }
}
