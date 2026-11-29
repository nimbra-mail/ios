import SwiftUI
import UIKit

/// A person's initials on their tone's gradient, as the desktop draws them, and their
/// picture over them once there is one: the initials show at once and the picture fades in
/// (without the fade under Reduce Motion). Decorative: the name beside it is what is read.
struct AvatarView: View {
    let person: Person
    /// The picture, decoded at its size.
    var image: UIImage?
    var size: CGFloat = 40
    /// The initials' size, when it is not the one that goes with `size` (a header's 44 pt
    /// avatar keeps the 13.5 pt of a 36 pt one).
    var initialsSize: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The kit's Avatar ring: white at 18%.
    static let ringOpacity = 0.18

    var body: some View {
        Circle()
            .fill(person.tone.gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(verbatim: person.initials)
                    .font(.custom("Geist-SemiBold", fixedSize: initialsSize ?? size * 0.36))
                    .foregroundStyle(Color.onAccent)
            }
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        // A logo with clear parts sits on white, as it was drawn to.
                        .background(Color.onAccent)
                        .clipShape(.circle)
                        .transition(.opacity)
                }
            }
            // The kit's hairline ring, over the initials and the picture alike: 1.43 pt on 40.
            .overlay {
                Circle().strokeBorder(Color.onAccent.opacity(Self.ringOpacity), lineWidth: size / 28)
            }
            // On whether there is a picture, not on the image: images compare by their data.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image != nil)
            .accessibilityHidden(true)
    }
}
