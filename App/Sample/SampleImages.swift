import SwiftUI

enum SampleImages {
    static let reliefWest = -45.0, reliefNorth = 55.0, reliefSpan = 150.0
    static let relief = image(SampleTerrain.relief(west: -45, north: 55, span: 150, pixels: 1500))

    static func image(_ bitmap: SampleTerrain.Bitmap) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bitmap.rgba) as CFData) else { return nil }
        return CGImage(width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bitmap.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
