import SwiftUI
import UIKit

/// A person's initials on their tone's gradient (or the colour picked for them, Avatar
/// color), as the desktop draws them, until their picture arrives; then the picture alone, crossfading in (no fade under Reduce Motion).
/// Decorative: the name beside it is what is read.
struct AvatarView: View {
    let person: Person
    /// The picture, decoded at its size.
    var image: UIImage?
    var size: CGFloat = 40
    /// The initials' size, when it is not the one that goes with `size` (a header's 44 pt
    /// avatar keeps the 13.5 pt of a 36 pt one).
    var initialsSize: CGFloat?
    /// Whose picked colour the initials have, when not `person`'s own address (the
    /// account's, on the user's mail from an alias).
    var colorAddress: String?
    /// None in a preview without one: the tone shows.
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The kit's Avatar ring: white at 18%.
    static let ringOpacity = 0.18

    var body: some View {
        ZStack {
            if let image {
                // The picture with no tone behind it, so nothing shows past its edge; the
                // ring over it as over the initials. A logo with clear parts sits on white,
                // as it was drawn to.
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .background(Color.onAccent)
                    .clipShape(.circle)
                    .overlay { ring }
                    .transition(.opacity)
            } else {
                Circle()
                    .fill(gradient)
                    .overlay {
                        Text(verbatim: person.initials)
                            .font(.custom("Geist-SemiBold", fixedSize: initialsSize ?? size * 0.36))
                            .foregroundStyle(Color.onAccent)
                    }
                    .overlay { ring }
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        // On whether there is a picture, not on the image: images compare by their data.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image != nil)
        .accessibilityHidden(true)
        .onAppear { app?.avatarColors.show(address) }
        .onChange(of: address) { _, new in app?.avatarColors.show(new) }
    }

    private var address: String { colorAddress ?? person.email }

    private var gradient: LinearGradient {
        app?.avatarColors.of(address).flatMap(Tone.gradient(picked:)) ?? person.tone.gradient
    }

    /// The kit's hairline ring, the same on the initials and on a picture, as the desktop
    /// lays it over both: white at 18%, 1.43 pt on 40.
    private var ring: some View {
        Circle().strokeBorder(Color.onAccent.opacity(Self.ringOpacity), lineWidth: size / 28)
    }
}
