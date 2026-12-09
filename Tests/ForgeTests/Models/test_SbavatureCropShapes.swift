import XCTest
@testable import Forge

/// One chip per change, but a crop per shape: a square and an upright frame
/// are two results, two speeds are one change in two amounts.
final class SbavatureCropShapesTests: BaseTestCase {
  func test_aFilmIsOfferedBothCropsAndOneSpeed() async throws {
    let film = try ProcessableFile(url: try await Fixture.video(at: path("clip.mp4"), seconds: 2))
    let offered = Tool.all(for: [film])
    let crops = offered.filter { $0.kind == .crop }.map(\.word)
    XCTAssertTrue(crops.contains("crop1x1"), "\(crops)")
    XCTAssertTrue(crops.contains("crop9x16"), "\(crops)")
    XCTAssertEqual(offered.filter { $0.kind == Tool(word: "speed2x")!.kind }.count, 1)
  }
}
