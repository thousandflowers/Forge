import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// A made JPEG is called `.jpg`, as Settings › Names and the README say.
final class SbavatureNamesTests: BaseTestCase {

  private func convert(_ source: URL, _ preset: RulePreset) async throws -> ProcessingHistory {
    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    return entry
  }

  /// Settings › Names promises `holiday.png → holiday.jpg`; the window wrote `.jpeg`.
  func test_aNewJPEGIsCalledJpg() async throws {
    let source = try Fixture.image(at: path("holiday.png"), width: 40, height: 30)
    let entry = try await convert(source, .make(format: .jpeg, quality: 80, category: .image))
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "holiday.jpg")
    XCTAssertEqual(FormatCatalog.name(for: .jpeg), "JPEG", "the format is still called JPEG")
  }

  /// A file already called `.jpeg` keeps what it is called.
  func test_aJPEGCalledJpegKeepsItsName() async throws {
    let source = try Fixture.image(at: path("keep.jpeg"), width: 40, height: 30)
    let entry = try await convert(source, .make(format: .jpeg, resize: ResizeSpec(width: 20), category: .image))
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "keep-20.jpeg")
  }
}
