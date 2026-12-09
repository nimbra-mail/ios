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
        return UIImage(cgImage: trimmingFrame(image) ?? image, scale: 1, orientation: .up)
    }

    /// The most of a side a frame may take: past it, what is inside is a mark on a
    /// background (a wordmark on black), not a round logo in a square.
    static let maxFrame = 0.15
    /// How far a channel may stray (of 255) and still be the frame's colour (JPEG noise).
    static let tolerance = 24

    /// A logo drawn as a circle inside a slightly larger square of one colour (GitHub's
    /// white circle on black) shows that colour as an uneven rim once cut round: the image
    /// cut to what is inside the frame, made square around its middle. Nil when there is
    /// no such frame: an edge that is not one opaque colour (a photo, a transparent logo),
    /// nothing inside it, a frame wider than `maxFrame`, or an inside far from square.
    static func trimmingFrame(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width >= 8, height >= 8 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let frame = Array(pixels[0..<4])
        guard frame[3] == 255 else { return nil }
        func isFrame(_ x: Int, _ y: Int) -> Bool {
            let i = (y * width + x) * 4
            return (0..<4).allSatisfy { abs(Int(pixels[i + $0]) - Int(frame[$0])) <= tolerance }
        }
        for x in 0..<width where !isFrame(x, 0) || !isFrame(x, height - 1) { return nil }
        for y in 0..<height where !isFrame(0, y) || !isFrame(width - 1, y) { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where !isFrame(x, y) {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let insideWidth = maxX - minX + 1, insideHeight = maxY - minY + 1
        guard Double(insideWidth) >= Double(width) * (1 - 2 * maxFrame),
              Double(insideHeight) >= Double(height) * (1 - 2 * maxFrame),
              abs(insideWidth - insideHeight) <= max(insideWidth, insideHeight) / 10
        else { return nil }
        let side = max(insideWidth, insideHeight)
        let x = min(max(minX + (insideWidth - side) / 2, 0), width - side)
        let y = min(max(minY + (insideHeight - side) / 2, 0), height - side)
        // Bitmap rows run top down, as CGImage's cropping does.
        return image.cropping(to: CGRect(x: x, y: y, width: side, height: side))
    }
}
