import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public func decodeImage(_ d: Data) -> CGImage? {
    CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
}
public func encode(_ i: CGImage, as t: UTType) -> Data? {
    let d = NSMutableData()
    guard let o = CGImageDestinationCreateWithData(d, t.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(o, i, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
    return CGImageDestinationFinalize(o) ? d as Data : nil
}
/// Red, green, blue and alpha of an image drawn as a square. The colours are not multiplied by alpha.
func pixels(_ image: CGImage, _ side: Int) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: side * side * 4)
    b.withUnsafeMutableBytes {
        let c = CGContext(
            data: $0.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    for k in stride(from: 0, to: b.count, by: 4) where b[k + 3] > 0 && b[k + 3] < 255 {
        let alpha = Int(b[k + 3])
        for q in 0..<3 { b[k + q] = UInt8(min(255, Int(b[k + q]) * 255 / alpha)) }
    }
    return b
}
/// An opaque image from red, green, blue and one unused byte per pixel.
func image(_ rgbx: [UInt8], _ width: Int, _ height: Int) -> CGImage? {
    CGDataProvider(data: Data(rgbx) as CFData).flatMap {
        CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    }
}
