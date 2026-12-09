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

    /// A white circle inset by `inset` in a black square, as GitHub's icon is drawn.
    private func circleInSquare(side: Int, inset: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset))
        }
    }

    @Test func aRoundLogoLosesTheSquareItWasDrawnIn() throws {
        let image = try #require(AvatarImage.decoded(circleInSquare(side: 120, inset: 6), pixels: 120))
        // Cut to the circle: 108 across, give or take its soft edge.
        #expect(abs(image.size.width - 108) <= 2)
        #expect(image.size.width == image.size.height)
    }

    @Test func aMarkOnAWideBackgroundIsLeftWhole() throws {
        // A small mark on black, as a wordmark is: the black is the picture, not a frame.
        let image = try #require(AvatarImage.decoded(circleInSquare(side: 120, inset: 40), pixels: 120))
        #expect(image.size == CGSize(width: 120, height: 120))
    }

    @Test func aPictureWithNoFrameIsLeftWhole() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).pngData { context in
            for x in 0..<100 {
                UIColor(hue: Double(x) / 100, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
                context.fill(CGRect(x: x, y: 0, width: 1, height: 100))
            }
        }
        let image = try #require(AvatarImage.decoded(photo, pixels: 100))
        #expect(image.size == CGSize(width: 100, height: 100))
    }
}
