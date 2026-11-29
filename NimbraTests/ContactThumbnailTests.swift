import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Nimbra

struct ContactThumbnailTests {
    /// A `side` pixels square picture of `type`: noise, which compresses badly, or one colour.
    private static func picture(side: Int, noise: Bool, type: UTType, alpha: Bool = false) throws -> Data {
        var random = SystemRandomNumberGenerator()
        let bytes = (0..<side * side * 4).map { index -> UInt8 in
            if index % 4 == 3 { return alpha ? 128 : 255 }
            return noise ? UInt8.random(in: 0...255, using: &random) : 90
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: (alpha ? CGImageAlphaInfo.last : .noneSkipLast).rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private static func size(of data: Data) throws -> (width: Int, height: Int, type: String) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (
            try #require(properties[kCGImagePropertyPixelWidth] as? Int),
            try #require(properties[kCGImagePropertyPixelHeight] as? Int),
            try #require(CGImageSourceGetType(source).map { $0 as String })
        )
    }

    @Test(arguments: [UTType.png, .jpeg])
    func aSmallPNGOrJPEGGoesAsItIs(type: UTType) throws {
        let small = try Self.picture(side: 120, noise: false, type: type)
        #expect(small.count <= ContactThumbnail.maxBytes)
        #expect(ContactThumbnail.prepared(small) == small)
    }

    @Test func aLargePictureIsDrawnSmallerAsAJPEGThatFits() throws {
        let large = try Self.picture(side: 1024, noise: true, type: .png)
        #expect(large.count > ContactThumbnail.maxBytes)

        let prepared = try #require(ContactThumbnail.prepared(large))
        let (width, height, type) = try Self.size(of: prepared)

        #expect(prepared.count <= ContactThumbnail.maxBytes)
        #expect(type == UTType.jpeg.identifier)
        #expect(width <= 512 && height <= 512)
        #expect(width >= 64)
    }

    @Test func anotherFormatBecomesAJPEGWithoutGrowing() throws {
        let tiff = try Self.picture(side: 100, noise: false, type: .tiff, alpha: true)

        let prepared = try #require(ContactThumbnail.prepared(tiff))
        let (width, height, type) = try Self.size(of: prepared)

        #expect(type == UTType.jpeg.identifier)
        #expect(width == 100 && height == 100)
    }

    @Test(arguments: [Data(), Data("not a picture".utf8), Data([0xFF, 0xD8, 0xFF]) + Data(count: ContactThumbnail.maxBytes)])
    func bytesThatAreNotAPictureAreLeftOut(bytes: Data) {
        #expect(ContactThumbnail.prepared(bytes) == nil)
    }
}
