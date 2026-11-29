import ImageIO
import UIKit

/// A picture's bytes as an image ready to draw at an avatar's size: ImageIO decodes it
/// straight to the size, so a large picture is never decoded whole and scaled down. Call
/// it off the main actor.
nonisolated enum AvatarImage {
    /// An image whose shorter side is `pixels` (or less, for a smaller picture), keeping
    /// its proportions and orientation, decoded now so drawing it costs nothing. Nil for
    /// bytes that are not an image.
    static func decoded(_ bytes: Data, pixels: UInt32) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        // The longest side that makes the shorter one `pixels`, never past the picture's own.
        let shortest = min(width, height)
        let longest = max(width, height)
        let side = min(longest, Int((Double(pixels) * Double(longest) / Double(shortest)).rounded(.up)))
        let thumbnail = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(side, 1),
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail) else { return nil }
        return UIImage(cgImage: image, scale: 1, orientation: .up)
    }
}
