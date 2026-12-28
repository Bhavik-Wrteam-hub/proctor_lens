import Flutter
import UIKit

/// A camera picture (BGRA) that becomes an upright JPEG, small enough to send.
struct Snapshot {
  private let bytes: Data
  private let width: Int
  private let height: Int
  private let bytesPerRow: Int
  private let rotation: Int
  private let isMirrored: Bool
  private let maxSide: Int
  private let quality: Int

  /// Nil when something is missing or the picture is not complete.
  init?(_ arguments: Any?) {
    guard let map = arguments as? [String: Any],
      let data = map["bytes"] as? FlutterStandardTypedData,
      let width = map["width"] as? Int,
      let height = map["height"] as? Int,
      let bytesPerRow = map["bytesPerRow"] as? Int,
      let rotation = map["rotation"] as? Int,
      let isMirrored = map["isMirrored"] as? Bool,
      let maxSide = map["maxSide"] as? Int,
      let quality = map["quality"] as? Int,
      width > 0, height > 0, maxSide > 0, bytesPerRow >= width * 4,
      data.data.count >= bytesPerRow * height
    else { return nil }
    self.bytes = data.data
    self.width = width
    self.height = height
    self.bytesPerRow = bytesPerRow
    self.rotation = rotation
    self.isMirrored = isMirrored
    self.maxSide = maxSide
    self.quality = quality
  }

  func jpeg() -> Data? {
    guard let provider = CGDataProvider(data: bytes as CFData),
      let picture = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(
          rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return nil }

    let scale = min(1, CGFloat(maxSide) / CGFloat(max(width, height)))
    let drawn = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
    let isTurned = rotation % 180 != 0
    let size = isTurned ? CGSize(width: drawn.height, height: drawn.width) : drawn
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).jpegData(
      withCompressionQuality: CGFloat(min(max(quality, 1), 100)) / 100
    ) { context in
      let canvas = context.cgContext
      canvas.translateBy(x: size.width / 2, y: size.height / 2)
      canvas.rotate(by: CGFloat(rotation) * .pi / 180)
      canvas.scaleBy(x: isMirrored ? -1 : 1, y: 1)
      UIImage(cgImage: picture).draw(
        in: CGRect(
          x: -drawn.width / 2, y: -drawn.height / 2, width: drawn.width, height: drawn.height))
    }
  }
}
