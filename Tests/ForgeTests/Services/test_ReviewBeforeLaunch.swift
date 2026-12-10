import AVFoundation
import XCTest
@testable import Forge

/// What a reading of the code found before 0.4.0, each as it was.
final class ReviewBeforeLaunchTests: BaseTestCase {
  // MARK: - A move, on a disk with no Trash

  func test_onADiskWithNoTrash_theOriginalIsTakenAway_asAMoveDoesThere() throws {
    let source = try Fixture.image(at: path("a.png"))
    try ProcessingCoordinator.takeAway(source) { _ in throw CocoaError(.featureUnsupported) }
    XCTAssertFalse(exists(source))
  }

  func test_aTrashThatFailsOtherwise_leavesTheOriginal_andSaysSo() throws {
    let source = try Fixture.image(at: path("a.png"))
    XCTAssertThrowsError(try ProcessingCoordinator.takeAway(source) { _ in throw CocoaError(.fileWriteNoPermission) })
    XCTAssertTrue(exists(source))
  }

  func test_aTrashThatWorks_isAllThatHappens() throws {
    let source = try Fixture.image(at: path("a.png")), bin = try folder("bin")
    try ProcessingCoordinator.takeAway(source) { url in
      let kept = bin.appendingPathComponent(url.lastPathComponent)
      try FileManager.default.moveItem(at: url, to: kept)
      return kept
    }
    XCTAssertTrue(exists(bin.appendingPathComponent("a.png")))
  }

  // MARK: - A sound's depth

  func test_twentyBitsAreWrittenInTwentyFour() {
    XCTAssertEqual([8, 16, 20, 24, 32].map(SampleDepth.whole), [8, 16, 24, 24, 32])
  }

  func test_aCompressedSoundHasSixteen_whateverItsFlagsSay() async throws {
    let wav = try Fixture.audio(at: path("song.wav"))
    let file = try ProcessableFile(url: wav)
    // The format Forge itself offers for a sound, which every macOS it runs on can write.
    let preset = RulePreset(name: "m4a", description: "", category: .audio, actions: [.convertFormat(to: try XCTUnwrap(ConvertKind.usual(for: file)))])
    let aac = try await coordinator().preview(file, with: preset, into: try folder("out")).outputURL
    XCTAssertEqual(SampleDepth.of(try AVAudioFile(forReading: aac)), 16)
  }
}
