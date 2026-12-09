import XCTest
import ImageIO
@testable import Forge

/// The size in a made file's name is the size made, said once.
final class SbavatureSizeNamesTests: BaseTestCase {

  private func convert(_ source: URL, _ preset: RulePreset) async throws -> ProcessingHistory {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return entry
  }

  private func width(_ url: URL?) throws -> Int {
    let source = try XCTUnwrap(url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) })
    return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)).width
  }

  /// `qa1_600px.png` became `qa1_600px-600.jpeg`: the size twice.
  func test_aSizeTheNameSaysIsNotSaidAgain() async throws {
    let source = try Fixture.image(at: path("qa1_30px.png"), width: 60, height: 40)
    let entry = try await convert(source, .make(format: .png, category: .image))
    XCTAssertEqual(try width(entry.outputURL), 30, "the word was done")
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "qa1_30px.png")
  }

  /// `--resize 1280x720` on 6000 x 4000 made 1080 x 720 called `big-1280`.
  func test_theSizeInTheNameIsTheSizeMade() async throws {
    let source = try Fixture.image(at: path("big.png"), width: 600, height: 400)
    let entry = try await convert(source, .make(format: .png, resize: ResizeSpec(width: 128, height: 72), category: .image))
    XCTAssertEqual(try width(entry.outputURL), 108)
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "big-108.png")
  }

  /// One width asked of a picture with no box is still that width.
  func test_aWidthAloneIsNamedByIt() async throws {
    let source = try Fixture.image(at: path("one.png"), width: 600, height: 400)
    let entry = try await convert(source, .make(format: .png, resize: ResizeSpec(width: 128), category: .image))
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "one-128.png")
  }
}
