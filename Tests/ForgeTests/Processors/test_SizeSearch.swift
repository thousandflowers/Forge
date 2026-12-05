import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Forge

/// A size asked for is kept with as little given up as fits: the best quality
/// under it, and where quality is not enough, the most pixels under it.
final class SizeSearchTests: BaseTestCase {
  private func size(_ url: URL) throws -> Int { try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize) }

  private func width(_ url: URL) -> Int {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)
    let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
    return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
  }

  private func made(_ source: URL, _ actions: [Forge.Operation]) async throws -> URL {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source),
      with: RulePreset(name: "size", description: "", category: .image, actions: actions),
      destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString.prefix(6))")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return try XCTUnwrap(entry.outputURL)
  }

  /// Under the size, and not far under it: what is left between the file and
  /// the size asked for is quality thrown away for nothing.
  private func assertFits(_ url: URL, under ceiling: Int, _ what: String, line: UInt = #line) throws {
    let bytes = try size(url)
    XCTAssertLessThanOrEqual(bytes, ceiling, what, line: line)
    XCTAssertGreaterThan(Double(bytes), Double(ceiling) * 0.9, "\(what): \(bytes) bytes for a ceiling of \(ceiling)", line: line)
  }

  func test_aJPEGUnderASize_keepsTheQualityThatFits() async throws {
    let source = try Fixture.noise(at: path("photo.png"), width: 900, height: 600)
    let whole = try size(try await made(source, [.convertFormat(to: .jpeg)]))
    for share in [0.92, 0.8, 0.66] {
      let ceiling = Int(Double(whole) * share)
      let out = try await made(source, [.convertFormat(to: .jpeg), .limitSize(bytes: ceiling)])
      try assertFits(out, under: ceiling, "\(Int(share * 100))% of what it was")
      XCTAssertEqual(width(out), 900, "quality was enough, so every pixel is still there")
    }
  }

  func test_aPNGUnderASize_keepsThePixelsThatFit() async throws {
    let source = try Fixture.noise(at: path("shot.png"), width: 800, height: 600)
    let whole = try size(try await made(source, []))
    for share in [0.6, 0.25] {
      let ceiling = Int(Double(whole) * share)
      let out = try await made(source, [.limitSize(bytes: ceiling)])
      try assertFits(out, under: ceiling, "\(Int(share * 100))% of what it was")
      XCTAssertLessThan(width(out), 800)
    }
  }

  /// Where the lowest quality is still too heavy, the pixels go, and no more
  /// of them than have to.
  func test_aJPEGFarUnderASize_losesQualityAndThenPixels() async throws {
    let source = try Fixture.noise(at: path("photo.png"), width: 900, height: 600)
    let whole = try size(try await made(source, [.convertFormat(to: .jpeg)]))
    let ceiling = whole / 12
    let out = try await made(source, [.convertFormat(to: .jpeg), .limitSize(bytes: ceiling)])
    try assertFits(out, under: ceiling, "a twelfth of what it was")
    XCTAssertLessThan(width(out), 900)
  }

  /// Written again to fit, an animation still plays as many times as it did:
  /// the second writing used to make it play for ever.
  func test_anAnimationUnderASize_keepsHowManyTimesItPlays() async throws {
    let still = try Fixture.noise(at: path("frame.png"), width: 240, height: 160)
    let frame = try XCTUnwrap(CGImageSourceCreateWithURL(still as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    let source = path("thrice.gif")
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(source as CFURL, UTType.gif.identifier as CFString, 3, nil))
    CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 3]] as CFDictionary)
    for _ in 0..<3 {
      CGImageDestinationAddImage(destination, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.25]] as CFDictionary)
    }
    XCTAssertTrue(CGImageDestinationFinalize(destination))

    let ceiling = try size(source) / 2
    let out = try await made(source, [.limitSize(bytes: ceiling)])
    XCTAssertLessThanOrEqual(try size(out), ceiling)
    let read = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
    let gif = (CGImageSourceCopyProperties(read, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    XCTAssertEqual(gif?[kCGImagePropertyGIFLoopCount] as? Int, 3)
    XCTAssertEqual(CGImageSourceGetCount(read), 3)
  }

  /// "Cannot get it under 2 kB; the smallest it goes is 2 kB" says nothing:
  /// two sizes that round to the same are said to the byte.
  func test_whatCannotBeReached_saysTwoSizesThatDiffer() {
    XCTAssertEqual(
      ImageProcessor.cannotFit("a.png", under: 300_000, smallest: 412_000),
      "Cannot get a.png under \(Int64(300_000).formatted(.byteCount(style: .file))); the smallest it goes is \(Int64(412_000).formatted(.byteCount(style: .file)))."
    )
    let close = ImageProcessor.cannotFit("a.png", under: 2_000, smallest: 2_104)
    XCTAssertTrue(close.contains(2_000.formatted()) && close.contains(2_104.formatted()), close)
    XCTAssertTrue(close.hasSuffix("bytes."), close)
  }

  func test_whatFitsAlready_isAsItWouldHaveBeen() async throws {
    let source = try Fixture.noise(at: path("photo.png"), width: 300, height: 200)
    let whole = try size(try await made(source, [.convertFormat(to: .jpeg)]))
    let out = try await made(source, [.convertFormat(to: .jpeg), .limitSize(bytes: whole * 2)])
    XCTAssertEqual(try size(out), whole)
  }
}
