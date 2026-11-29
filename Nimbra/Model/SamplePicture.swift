import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture the sample engine makes for a demo sender: a colour with a simple white mark,
/// drawn in code as a PNG. Never anyone's photo or a real company's logo.
nonisolated struct SamplePicture: Hashable, Sendable {
    nonisolated enum Mark: Hashable, Sendable {
        /// A dot: a company's logo.
        case dot
        /// A head and shoulders: a person's photo.
        case person
        /// A square: a website's icon.
        case square
    }

    let color: UInt32
    let mark: Mark

    /// The picture as PNG bytes, `pixels` square. Nil only when encoding fails.
    func png(pixels: UInt32) -> Data? {
        let side = Int(min(max(pixels, 1), 1024))
        let background = [(color >> 16) & 0xFF, (color >> 8) & 0xFF, color & 0xFF].map { UInt8($0) }
        let markColor = background.map { UInt8((Double($0) * 0.08 + 255 * 0.92).rounded()) }
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        for row in 0..<side {
            for column in 0..<side {
                let x = (Double(column) + 0.5) / Double(side)
                let y = (Double(row) + 0.5) / Double(side)
                let rgb = isMark(x: x, y: y) ? markColor : background
                let index = (row * side + column) * 4
                bytes[index] = rgb[0]
                bytes[index + 1] = rgb[1]
                bytes[index + 2] = rgb[2]
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                  width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                  decode: nil, shouldInterpolate: false, intent: .defaultIntent
              )
        else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// Whether the point (0 to 1, from the top left) is on the mark.
    private func isMark(x: Double, y: Double) -> Bool {
        func inCircle(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Bool {
            let dx = (x - cx) / rx, dy = (y - cy) / ry
            return dx * dx + dy * dy <= 1
        }
        return switch mark {
        case .dot: inCircle(0.5, 0.5, 0.2, 0.2)
        case .person: inCircle(0.5, 0.38, 0.16, 0.16) || inCircle(0.5, 0.92, 0.32, 0.28)
        case .square: abs(x - 0.5) <= 0.18 && abs(y - 0.5) <= 0.18
        }
    }
}
