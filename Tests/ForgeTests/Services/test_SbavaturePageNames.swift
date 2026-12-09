import XCTest
@testable import Forge

/// Pages and frames are numbered from the first, so the first sorts first:
/// `three.png` used to come after `three-002.png` in the Finder.
final class SbavaturePageNamesTests: BaseTestCase {

  private func pages(of pdf: URL) async throws -> ProcessingHistory {
    let preset = RulePreset(name: "PNG", description: "", category: .document, actions: [.convertFormat(to: .png)])
    return try await coordinator().processFile(
      try ProcessableFile(url: pdf), with: preset, destinationMode: .copyTo, destinationURL: try folder("out-\(UUID().uuidString)")
    ) { _ in }
  }

  func test_everyPageIsNumbered_theFirstToo() async throws {
    let entry = try await pages(of: try Fixture.pdf(at: path("three.pdf"), pages: 3))
    XCTAssertEqual(entry.status, .completed, entry.errorMessage ?? "")
    XCTAssertEqual(entry.outputURL?.lastPathComponent, "three-001.png")
    XCTAssertEqual(entry.outputs.map(\.lastPathComponent), ["three-001.png", "three-002.png", "three-003.png"])
    XCTAssertTrue(entry.outputs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
  }

  func test_onePageHasNoNumber() async throws {
    let entry = try await pages(of: try Fixture.pdf(at: path("one.pdf"), pages: 1))
    XCTAssertEqual(entry.outputs.map(\.lastPathComponent), ["one.png"])
  }

  /// A file that comes with a companion is not a set of pages: an OBJ keeps
  /// its name beside the material library it names.
  func test_aCompanionIsNotAPage() {
    XCTAssertNil(ProcessingCoordinator.pageDigits(of: ["model.mtl"].map { URL(fileURLWithPath: "/w/\($0)") }, workBase: "model"))
    XCTAssertEqual(ProcessingCoordinator.pageDigits(of: ["w-002.png", "w-003.png"].map { URL(fileURLWithPath: "/w/\($0)") }, workBase: "w"), 3)
    XCTAssertNil(ProcessingCoordinator.pageDigits(of: [], workBase: "w"))
  }
}
