import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Forge

/// A picture nothing asks to change keeps its pixels, and is not handed back
/// heavier than it came.
final class SbavaturePixelsTests: BaseTestCase {

  private typealias Tags = [CFString: Any]

  private func photograph(_ name: String) throws -> URL {
    try Fixture.image(at: path(name), width: 900, height: 600, metadata: [
      kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45.4408, kCGImagePropertyGPSLongitude: 12.3155] as Tags,
      kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Fake", kCGImagePropertyTIFFModel: "Camera One", kCGImagePropertyTIFFArtist: "Mario Rossi"] as Tags,
      kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:09:05 12:00:00"] as Tags,
    ])
  }

  private func convert(_ source: URL, _ actions: [Forge.Operation]) async throws -> URL {
    var preset = RulePreset.make()
    preset.actions = actions
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return try XCTUnwrap(entry.outputURL)
  }

  private func properties(of url: URL) throws -> Tags {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? Tags)
  }

  /// Every pixel as it decodes, eight bits a channel.
  private func pixels(of url: URL) throws -> Data {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    var bytes = Data(count: image.width * image.height * 4)
    try bytes.withUnsafeMutableBytes { buffer in
      let context = try XCTUnwrap(CGContext(
        data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ))
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return bytes
  }

  // MARK: - Item 7: words that only take metadata out

  /// `_nogps` re-encoded the JPEG: 38.5 dB, and 8% heavier.
  func test_noGPS_takesThePlaceAndLeavesEveryPixel() async throws {
    let source = try photograph("holiday.jpg")
    let output = try await convert(source, [.tool(.without(.gps))])

    XCTAssertEqual(try pixels(of: output), try pixels(of: source), "not one pixel is decoded and written again")
    let tags = try properties(of: output)
    XCTAssertNil(tags[kCGImagePropertyGPSDictionary], "the place is gone")
    XCTAssertEqual((tags[kCGImagePropertyTIFFDictionary] as? Tags)?[kCGImagePropertyTIFFMake] as? String, "Fake", "and the rest is there")
    XCTAssertLessThanOrEqual(size(of: output), size(of: source))
  }

  func test_privacy_takesThePersonAndLeavesEveryPixel() async throws {
    let source = try photograph("portrait.jpg")
    let output = try await convert(source, [.stripMetadata(policy: .stripAll)])

    XCTAssertEqual(try pixels(of: output), try pixels(of: source))
    let tags = try properties(of: output)
    let tiff = tags[kCGImagePropertyTIFFDictionary] as? Tags ?? [:]
    XCTAssertNil(tags[kCGImagePropertyGPSDictionary])
    XCTAssertNil(tiff[kCGImagePropertyTIFFMake])
    XCTAssertNil(tiff[kCGImagePropertyTIFFArtist])
    XCTAssertNil((tags[kCGImagePropertyExifDictionary] as? Tags)?[kCGImagePropertyExifDateTimeOriginal])
    let bytes = try Data(contentsOf: output)
    for word in ["Mario Rossi", "Camera One"] {
      XCTAssertNil(bytes.range(of: Data(word.utf8)), "still says \(word)")
    }
  }

  /// The position moved to its grid corner is still a change of metadata only.
  func test_roughGPS_movesThePlaceAndLeavesEveryPixel() async throws {
    let source = try photograph("square.jpg")
    let output = try await convert(source, [.tool(.roughGPS(10))])

    XCTAssertEqual(try pixels(of: output), try pixels(of: source))
    let gps = try XCTUnwrap(try properties(of: output)[kCGImagePropertyGPSDictionary] as? Tags)
    let expected = PrivacyFilter.snapped(latitude: 45.4408, longitude: 12.3155, within: 10)
    XCTAssertEqual((gps[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue ?? 0, expected.latitude, accuracy: 0.0001)
  }
}
