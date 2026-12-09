import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Forge

/// A WebP says what a PNG or a HEIC says about the photo: the camera, the
/// moment and the place, unless the place was asked to go. It used to say
/// nothing at all.
final class SbavatureWebPDetailsTests: BaseTestCase {

  private func photo() throws -> URL {
    try Fixture.image(at: path("holiday.jpg"), metadata: [
      kCGImagePropertyOrientation: 6,
      kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45.4408, kCGImagePropertyGPSLongitude: 12.3155] as [CFString: Any],
      kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Fake", kCGImagePropertyTIFFModel: "Camera One"] as [CFString: Any],
    ])
  }

  private func webp(_ policy: PrivacyPolicy?) async throws -> [CFString: Any] {
    try XCTSkipIf(ExternalTools.locate("cwebp") == nil, "cwebp writes WebP")
    let type = try XCTUnwrap(UTType("org.webmproject.webp"))
    var actions: [Forge.Operation] = [.convertFormat(to: type)]
    if let policy { actions.append(.stripMetadata(policy: policy)) }
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: try photo()),
      with: RulePreset(name: "t", description: "", category: .image, actions: actions),
      destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(try XCTUnwrap(entry.outputURL) as CFURL, nil))
    return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
  }

  func test_aWebPKeepsTheCameraAndThePlace() async throws {
    let properties = try await webp(nil)
    XCTAssertNotNil(properties[kCGImagePropertyGPSDictionary])
    XCTAssertEqual((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] as? String, "Fake")
    // Turned upright on the way, and not turned again by the note it carried.
    XCTAssertEqual((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1, 1)
  }

  func test_aWebPLosesThePlaceWhenAsked() async throws {
    let properties = try await webp(.stripLocation)
    XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
    XCTAssertEqual((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] as? String, "Fake")
  }
}
