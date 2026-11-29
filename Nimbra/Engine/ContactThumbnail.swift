import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A card's thumbnail as the engine keeps it: a PNG or JPEG of at most `maxBytes`. One that
/// already is goes as it is; anything else is drawn smaller as a JPEG until it fits.
nonisolated enum ContactThumbnail {
    /// The engine leaves out a thumbnail past this.
    static let maxBytes = 128 * 1024
    /// The longest sides tried, largest first (512 is past what an avatar draws at 3x),
    /// never above the picture's own.
    static let sides = [512, 384, 256, 192, 128, 96, 64]
    static let quality = 0.8

    /// Nil for bytes that are not an image, or one that never fits.
    static func prepared(_ data: Data) -> Data? {
        if data.count <= maxBytes, isPNGOrJPEG(data) { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let longest = longestSide(of: source) ?? sides[0]
        var tried: Set<Int> = []
        for side in sides.map({ min($0, longest) }) where tried.insert(side).inserted {
            guard let image = thumbnail(of: source, side: side) else { return nil }
            if let jpeg = jpeg(image), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    static func isPNGOrJPEG(_ data: Data) -> Bool {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) || data.starts(with: [0xFF, 0xD8, 0xFF])
    }

    private static func longestSide(of source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return max(width, height)
    }

    private static func thumbnail(of source: CGImageSource, side: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A transparent picture gets a white background: JPEG has no alpha.
    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
