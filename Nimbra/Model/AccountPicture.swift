import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture the user chose for an account, made into what the engine keeps: a JPEG of at
/// most `maxBytes`, `maxSide` pixels a side at most and `minSide` at least, read with
/// ImageIO so a large photo is never decoded whole. Call it off the main actor.
nonisolated enum AccountPicture {
    /// The engine refuses a picture past this.
    static let maxBytes = 1_000_000
    /// Past what any avatar draws (64 pt at 3x), and well under the engine's 2048.
    static let maxSide = 1024
    /// The engine refuses a picture smaller than this.
    static let minSide = 32
    /// The sides tried, largest first, until the JPEG fits.
    static let sides = [1024, 768, 512, 384, 256]
    static let quality = 0.85

    /// Bytes that are not a picture, or one too small to be kept.
    static let unreadable = MailError.invalid(String(localized: "Nimbra could not read that file. Choose another picture."))

    /// The picture as a JPEG the engine takes; nil when it is not an image, is smaller than
    /// `minSide`, or never fits.
    static func prepared(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              min(width, height) >= minSide
        else { return nil }
        let longest = max(width, height)
        var tried: Set<Int> = []
        for side in sides.map({ min($0, longest) }) where tried.insert(side).inserted {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
            guard min(image.width, image.height) >= minSide else { return nil }
            if let jpeg = jpeg(image), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    /// No metadata goes with it (no location, no camera): only the pixels.
    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
