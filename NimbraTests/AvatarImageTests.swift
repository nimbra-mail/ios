import Foundation
import Testing
import UIKit
@testable import Nimbra

/// Pictures are decoded straight to the size an avatar draws, never whole.
struct AvatarImageTests {
    private func png(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    @Test func aLargePictureComesAtTheSizeAsked() throws {
        let image = try #require(AvatarImage.decoded(png(width: 1024, height: 512), pixels: 64))
        #expect(image.scale == 1)
        #expect(image.size.height == 64)
        #expect(image.size.width == 128)
    }

    @Test func aSmallPictureIsNeverMadeLarger() throws {
        let image = try #require(AvatarImage.decoded(png(width: 40, height: 40), pixels: 128))
        #expect(image.size == CGSize(width: 40, height: 40))
    }

    @Test func bytesThatAreNoImageGiveNothing() {
        #expect(AvatarImage.decoded(Data("not an image".utf8), pixels: 64) == nil)
        #expect(AvatarImage.decoded(Data(), pixels: 64) == nil)
    }
}
