import Observation
import UIKit

/// One avatar's picture, as `SenderPictures` finds it. Each `SenderAvatar` owns one and
/// observes only it, so a picture arriving redraws the avatars that show it and no other.
@Observable
final class SenderPictureSlot {
    /// The picture, decoded at its size; nil while there is none (the initials show).
    var image: UIImage?
}
