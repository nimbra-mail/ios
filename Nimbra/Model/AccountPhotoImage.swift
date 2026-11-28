import UIKit

/// An account's photo as an image ready to draw, decoded once on an engine thread so the
/// avatars that show it never decode on the main actor.
nonisolated enum AccountPhotoImage {
    /// Large enough for the biggest account avatar (64 pt at 3x).
    static let pixels: CGFloat = 192

    /// Nil for bytes that are not an image.
    static func decoded(_ bytes: Data) -> UIImage? {
        guard let image = UIImage(data: bytes, scale: 1) else { return nil }
        let shortest = min(image.size.width, image.size.height)
        guard shortest > 0 else { return nil }
        if shortest > pixels {
            let scale = pixels / shortest
            let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
            if let thumbnail = image.preparingThumbnail(of: size) { return thumbnail }
        }
        return image.preparingForDisplay() ?? image
    }
}
