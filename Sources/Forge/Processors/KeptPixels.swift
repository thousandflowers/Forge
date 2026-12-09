import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture whose pixels nothing asks to change, written without decoding them.
///
/// `_nogps` and `_privacy` take out what a photo says about itself, and used to
/// decode the JPEG and write it again for that: 38.5 dB, and 8% heavier. The
/// compressed pixels are now carried across as they are, and only what is
/// said around them is written again.
enum KeptPixels {

  /// Nil where something asks for pixels, or where this kind of file cannot be
  /// told something new without being written again: then it is, as before.
  /// - Parameters:
  ///   - asked: the chain as it was asked for, before Settings filled it in.
  ///   - operations: the chain as it runs, which says what to leave behind.
  static func attempt(asked: [Operation], operations: [Operation], on input: URL, to output: URL) -> ProcessingResult? {
    let start = Date()
    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), CGImageSourceGetCount(source) == 1,
          let typeName = CGImageSourceGetType(source), let type = UTType(typeName as String),
          UTType(filenameExtension: output.pathExtension) == type,
          asked.allSatisfy({ keepsPixels($0, of: type) }),
          let read = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let size = upright(read),
          let written = rewritten(input, as: type, read: read, by: operations),
          // A ceiling it does not fit as it is is reached the usual way.
          ImageProcessor.sizeCeiling(from: operations).map({ written.count <= $0 }) ?? true,
          (try? written.write(to: output)) != nil else { return nil }
    return ProcessingResult(outputURL: output, outputSize: Int64(written.count), outputDimensions: size, duration: Date().timeIntervalSince(start))
  }

  /// The file as it is, where nothing it says is to change: written again it
  /// was heavier for nothing, 130 KB to 140 and a PNG 4.7 KB to 17. A JPEG
  /// that is to say less says it around the pixels it has.
  private static func rewritten(_ input: URL, as type: UTType, read: [CFString: Any], by operations: [Operation]) -> Data? {
    if (PrivacyFilter.filter(read, by: operations) as NSDictionary).isEqual(to: read) { return try? Data(contentsOf: input) }
    guard type.conforms(to: .jpeg) else { return nil }
    // Said as it would be said of the photo written again, but for which way
    // up: these pixels are still the way they were stored.
    let turned = (read[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    return try? JPEGHead.rewrite(input, size: stored(read), saying: PrivacyFilter.filter(ImageProcessor.carried(read, turned: turned), by: operations))
  }

  /// What leaves the pixels as they are: the same format, what is said about
  /// them, and a ceiling the file may fit already.
  private static func keepsPixels(_ operation: Operation, of type: UTType) -> Bool {
    switch operation {
    case .convertFormat(let target): return target == type
    case .stripMetadata, .tool(.without), .tool(.roughGPS), .limitSize: return true
    default: return false
    }
  }

  private static func stored(_ read: [CFString: Any]) -> (width: Int, height: Int)? {
    guard let width = (read[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
          let height = (read[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue else { return nil }
    return (width, height)
  }

  /// The size it is seen at, turned the way its note says.
  private static func upright(_ read: [CFString: Any]) -> (width: Int, height: Int)? {
    guard let size = stored(read) else { return nil }
    let lies = ((read[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) > 4
    return lies ? (size.height, size.width) : size
  }
}

/// The segments of a JPEG before its picture, where what it says is kept.
enum JPEGHead {
  enum Refusal: Error { case notOne }

  private static let startOfScan: UInt8 = 0xDA
  /// EXIF and XMP, IPTC, and comments: what is said about a picture. The rest
  /// of the head - tables, frame, colour profile, density - is how to draw it.
  private static let saying: Set<UInt8> = [0xE1, 0xED, 0xFE]
  private static let density: UInt8 = 0xE0
  private static let profileOrIndex: UInt8 = 0xE2

  /// The same picture, saying what `properties` say. They are written by
  /// ImageIO onto a blank picture the same size, the way they would be
  /// written onto the photo, and moved across.
  static func rewrite(_ url: URL, size: (width: Int, height: Int)?, saying properties: [CFString: Any]) throws -> Data {
    let data = try Data(contentsOf: url)
    guard let (head, picture) = parts(of: data),
          // A second picture after the first, an HDR gain map, is found by an
          // offset this would move.
          !head.contains(where: { marker(of: $0) == profileOrIndex && $0.dropFirst(4).starts(with: Data("MPF".utf8)) }),
          let size, let blank = blank(width: size.width, height: size.height, saying: properties),
          let (said, _) = parts(of: blank) else { throw Refusal.notOne }
    let leading = head.prefix { marker(of: $0) == density }
    let drawing = head.dropFirst(leading.count).filter { !saying.contains(marker(of: $0)) }
    let words = said.filter { saying.contains(marker(of: $0)) }
    return ([Data([0xFF, 0xD8])] + leading + words + drawing + [picture]).reduce(into: Data()) { $0.append($1) }
  }

  private static func marker(of segment: Data) -> UInt8 { segment[segment.startIndex + 1] }

  /// Each segment whole, marker and all, and everything from the scan on.
  private static func parts(of data: Data) -> ([Data], Data)? {
    let bytes = [UInt8](data)
    guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
    var index = 2, head: [Data] = []
    while index + 4 <= bytes.count, bytes[index] == 0xFF {
      let marker = bytes[index + 1]
      if marker == 0xFF { index += 1; continue }
      if marker == startOfScan { return (head, data.subdata(in: index..<bytes.count)) }
      let length = Int(bytes[index + 2]) << 8 | Int(bytes[index + 3])
      guard length >= 2, index + 2 + length <= bytes.count else { return nil }
      head.append(data.subdata(in: index..<(index + 2 + length)))
      index += 2 + length
    }
    return nil
  }

  /// A picture of nothing, that size, saying that.
  private static func blank(width: Int, height: Int, saying properties: [CFString: Any]) -> Data? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ), let image = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
