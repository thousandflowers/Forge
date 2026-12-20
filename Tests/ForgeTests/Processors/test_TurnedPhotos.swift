import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Forge

/// A phone held upright stores its picture on its side and writes a tag that
/// says which way is up. `_privacy` takes what a photo says about itself out:
/// were the turn only in the tag, a viewer that ignores the tag would show
/// the photo lying down. The turn has to be in the pixels (#98).
final class TurnedPhotoTests: BaseTestCase {

  /// The photo as it is seen: taller than wide, and wider than 800 so that
  /// `_800px` really makes it smaller.
  private static let seen = (width: 1200, height: 1600)

  /// How each EXIF orientation stores a picture that is seen as red green
  /// over blue white: the quarters as stored, top left to bottom right, and
  /// whether what is stored lies on its side. From the EXIF specification,
  /// not from any code that turns pictures.
  private static let stored: [(orientation: Int, quarters: [Quarters.Colour], liesOnItsSide: Bool)] = [
    (1, [.red, .green, .blue, .white], false),
    (2, [.green, .red, .white, .blue], false),
    (3, [.white, .blue, .green, .red], false),
    (4, [.blue, .white, .red, .green], false),
    (5, [.red, .blue, .green, .white], true),
    (6, [.green, .white, .red, .blue], true),
    (7, [.white, .green, .blue, .red], true),
    (8, [.blue, .red, .white, .green], true),
  ]

  private static let upright: [Quarters.Colour] = [.red, .green, .blue, .white]

  func test_privacyWithAWidth_turnsEveryOrientationUprightInThePixels() async throws {
    for row in Self.stored {
      try await check(orientation: row.orientation, quarters: row.quarters, liesOnItsSide: row.liesOnItsSide)
    }
  }

  // MARK: - One orientation

  private func check(orientation: Int, quarters: [Quarters.Colour], liesOnItsSide: Bool) async throws {
    let name = "o\(orientation)"
    let source = try photo(orientation: orientation, quarters: quarters, liesOnItsSide: liesOnItsSide)
    // The fixture is what it says: stored the way the table says, and seen
    // upright by ImageIO's own turn, which is not the one Forge uses.
    XCTAssertEqual(try Quarters.read(source), quarters, "\(name): the fixture as stored")
    XCTAssertEqual(Quarters.read(try Self.seenThroughTheTag(source)), Self.upright, "\(name): the fixture as seen")

    // What the name asks for, the way the CLI, the app and a watched folder read it.
    guard case .run(let preset) = Arrival.of(source, folderPreset: nil, presets: [], onlyWhenRenamed: false) else {
      return XCTFail("\(name): the name asks for nothing")
    }
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(name)")
    ) { _ in }
    let made = try XCTUnwrap(entry.outputs.first, "\(name): nothing was written")

    // Read without the tag, the way a viewer that ignores it reads it.
    XCTAssertEqual(try Quarters.read(made), Self.upright, "\(name): on its side for a viewer that ignores the tag")
    let said = try Self.properties(of: made)
    XCTAssertEqual(said[kCGImagePropertyPixelWidth] as? Int, 800, "\(name): the width asked for, as seen")
    XCTAssertEqual(Double(said[kCGImagePropertyPixelHeight] as? Int ?? 0), 1067, accuracy: 1, "\(name): still taller than wide")
    XCTAssertEqual((said[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1, 1, "\(name): a tag that would turn it again")
    XCTAssertNil(said[kCGImagePropertyGPSDictionary], "\(name): the location is still there")
    let tiff = said[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    XCTAssertNil(tiff?[kCGImagePropertyTIFFMake], "\(name): the camera maker is still there")
    XCTAssertNil(tiff?[kCGImagePropertyTIFFModel], "\(name): the camera model is still there")
    let exif = said[kCGImagePropertyExifDictionary] as? [CFString: Any]
    XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal], "\(name): the moment it was taken is still there")
  }

  // MARK: - Fixtures

  /// A JPEG stored the way a camera stores orientation `orientation`, saying
  /// where, with what and when it was taken, named for `_800px_privacy`.
  private func photo(orientation: Int, quarters: [Quarters.Colour], liesOnItsSide: Bool) throws -> URL {
    let (width, height) = liesOnItsSide ? (Self.seen.height, Self.seen.width) : (Self.seen.width, Self.seen.height)
    let url = path("o\(orientation)_800px_privacy.jpg")
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    let said: [CFString: Any] = [
      kCGImagePropertyOrientation: orientation,
      kCGImagePropertyTIFFDictionary: [
        kCGImagePropertyTIFFOrientation: orientation,
        kCGImagePropertyTIFFMake: "Forge",
        kCGImagePropertyTIFFModel: "Test Camera",
      ],
      kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:21 10:00:00"],
      kCGImagePropertyGPSDictionary: [
        kCGImagePropertyGPSLatitude: 45.43, kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 12.33, kCGImagePropertyGPSLongitudeRef: "E",
      ],
    ]
    CGImageDestinationAddImage(destination, try Self.picture(width: width, height: height, quarters), said as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return url
  }

  /// Four quarters in the colours given, top left to bottom right.
  private static func picture(width: Int, height: Int, _ quarters: [Quarters.Colour]) throws -> CGImage {
    let context = try XCTUnwrap(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    for (index, colour) in quarters.enumerated() {
      let painted = try XCTUnwrap(upright.firstIndex(of: colour).map { Quarters.colours[$0] }, "\(colour) is not one of the four")
      context.setFillColor(painted)
      // Drawn from the bottom: the top half starts half way up.
      context.fill(CGRect(x: index % 2 * width / 2, y: index < 2 ? height / 2 : 0, width: width / 2, height: height / 2))
    }
    return try XCTUnwrap(context.makeImage())
  }

  /// As a viewer that reads the tag shows it.
  private static func seenThroughTheTag(_ url: URL) throws -> CGImage {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 400,
    ]
    return try XCTUnwrap(CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary))
  }

  private static func properties(of url: URL) throws -> [CFString: Any] {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
  }
}
