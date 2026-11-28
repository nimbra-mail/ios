import NimbraCore
import SwiftUI

/// A person's avatar with their picture from the sources in Settings once it is found
/// (`SenderPictures`): asked for while it is on screen, at the size it is drawn.
/// `authenticity` is what the mail it stands for says, passed on as it is.
struct SenderAvatar: View {
    let person: Person
    var authenticity: Authenticity = .unknown
    var size: CGFloat = 40
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        AvatarView(person: person, image: key.flatMap { app.pictures.images[$0] }, size: size)
            .onAppear {
                if let key { app.pictures.show(key) }
            }
            .onDisappear {
                if let key { app.pictures.hide(key) }
            }
            .onChange(of: key) { old, new in
                if let old { app.pictures.hide(old) }
                if let new { app.pictures.show(new) }
            }
    }

    private var key: SenderPictureKey? {
        SenderPictureKey(person: person, authenticity: authenticity, points: size, scale: displayScale)
    }
}
