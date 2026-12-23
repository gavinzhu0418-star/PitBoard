import AppKit
import SwiftUI

/// The pictures that come with PitBoard, all of them rendered from 3D models
enum Art {
    /// Decoded, so that nothing is left to do when it is shown
    static func named(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return canvas(image.width, image.height) { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) }
    }

    /// A picture in the format that the graphics hardware takes as it is. Pixels, y pointing up
    static func canvas(_ width: Int, _ height: Int, _ drawing: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        drawing(context)
        return context.makeImage()
    }
}

/// A picture that exists once with black and once with white paint. Every other colour lies in between: a pixel shows as
/// much of it as it changes from one to the other, so reflections and shadows stay as they are.
@MainActor
final class Painted {
    static let tyre = Painted("tyre")

    private struct Pixel {
        var colour: SIMD3<Float>   // linear light
        var alpha: Float
    }

    private let width: Int
    private let height: Int
    private let black: [Pixel]
    private let white: [Pixel]
    private var images: [Paint: CGImage] = [:]

    private init(_ name: String) {
        let pictures = ["\(name)-black", "\(name)-white"].map { Art.named($0) }
        width = pictures[0]?.width ?? 0
        height = pictures[0]?.height ?? 0
        black = Self.pixels(pictures[0])
        white = Self.pixels(pictures[1])
    }

    func image(_ paint: Paint) -> CGImage? {
        if let known = images[paint] { return known }
        guard width > 0, black.count == width * height, white.count == black.count else { return nil }
        let colour = SIMD3<Float>(Self.linear(Float(paint.red)), Self.linear(Float(paint.green)), Self.linear(Float(paint.blue)))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in black.indices where black[i].alpha > 0 {
            let light = black[i].colour + (white[i].colour - black[i].colour) * colour
            let alpha = black[i].alpha
            for channel in 0..<3 { bytes[i * 4 + channel] = UInt8(min(max(Self.encoded(light[channel]) * alpha, 0), 1) * 255 + 0.5) }
            bytes[i * 4 + 3] = UInt8(alpha * 255 + 0.5)
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                            shouldInterpolate: true, intent: .defaultIntent)
        images[paint] = image
        return image
    }

    private static func pixels(_ picture: CGImage?) -> [Pixel] {
        guard let picture, let data = picture.dataProvider?.data as Data? else { return [] }
        var result: [Pixel] = []
        result.reserveCapacity(picture.width * picture.height)
        data.withUnsafeBytes { bytes in
            for y in 0..<picture.height {
                for x in 0..<picture.width {
                    let at = y * picture.bytesPerRow + x * 4   // blue, green, red, alpha
                    let alpha = Float(bytes[at + 3]) / 255
                    func light(_ channel: Int) -> Float { alpha > 0 ? linear(Float(bytes[at + channel]) / 255 / alpha) : 0 }
                    result.append(Pixel(colour: SIMD3(light(2), light(1), light(0)), alpha: alpha))
                }
            }
        }
        return result
    }

    private nonisolated static func linear(_ value: Float) -> Float { value <= 0.04045 ? value / 12.92 : powf((value + 0.055) / 1.055, 2.4) }
    private nonisolated static func encoded(_ value: Float) -> Float { value <= 0.0031308 ? value * 12.92 : 1.055 * powf(value, 1 / 2.4) - 0.055 }
}

/// One of the pictures above, as tall as it is asked to be
struct Picture: View {
    let image: CGImage?
    let height: CGFloat

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: height * CGFloat(image.width) / CGFloat(image.height), height: height)
        }
    }
}
