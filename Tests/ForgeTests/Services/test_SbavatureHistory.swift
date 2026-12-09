import XCTest
import ImageIO
@testable import Forge

/// History says what was done to a file, and Run again does it again: words
/// from the folders it was in too, not only the preset the folder runs.
final class SbavatureHistoryTests: BaseTestCase {
  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  @MainActor private var instagram: RulePreset {
    get throws { try XCTUnwrap(AppModel.defaultPresets.first { $0.name == "Instagram square" }) }
  }

  /// Put into `QA-Trip_500px` in a folder that makes Instagram squares, a
  /// picture comes out 500 wide, and History says 500, not 1080 × 1080.
  @MainActor func test_aFolderWord_isWhatHistoryKeeps() async throws {
    let watched = try folder("watched")
    let trip = try folder("watched/QA-Trip_500px")
    let source = try Fixture.image(at: trip.appendingPathComponent("shot.png"), width: 800, height: 600)
    var preset = try instagram
    preset.inherited = PathWords(file: source, root: watched).read(for: .png)

    let entry = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    XCTAssertEqual(width(of: try XCTUnwrap(entry.outputURL)), 500)

    let history = try await store.loadHistory()
    let kept = try XCTUnwrap(history.first)
    XCTAssertEqual(kept.actions?.contains(.resize(width: 500, height: nil, fitMode: .proportional)), true, "\(kept.actions ?? [])")
    let said = HistoryRun(entries: [kept]).sentence(before: nil, after: nil).rest
    XCTAssertTrue(said.contains("500"), said)
    XCTAssertFalse(said.contains("1080"), said)

    // Run again has no folder to read: what was kept is all it has.
    let again = try await coordinator().processFile(
      try ProcessableFile(url: source), with: try XCTUnwrap(kept.rerunPreset), destinationMode: .copyTo, destinationURL: try folder("again")
    ) { _ in }
    XCTAssertEqual(width(of: try XCTUnwrap(again.outputURL)), 500)
  }

  /// A word typed on the file is kept as what was done, not only as a word.
  @MainActor func test_aWordInTheName_isInTheChainKept() async throws {
    let source = try Fixture.image(at: path("qa1_600px.png"), width: 800, height: 600)
    var preset = try instagram
    preset.said = NameReport(source.lastPathComponent)
    _ = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    let history = try await store.loadHistory()
    let kept = try XCTUnwrap(history.first)
    XCTAssertEqual(kept.actions?.contains(.resize(width: 600, height: nil, fitMode: .proportional)), true, "\(kept.actions ?? [])")
    XCTAssertEqual(kept.words?.map(\.word), ["600px"])
  }

  /// A preset that nothing changed is kept as it is, `if` and all, so a preset
  /// saved from History is still the one that ran.
  @MainActor func test_aPresetNothingChanged_isKeptAsItIs() async throws {
    let source = try Fixture.image(at: path("plain.png"), width: 400, height: 300)
    let preset = try instagram
    _ = try await coordinator().processFile(
      try ProcessableFile(url: source), with: preset, destinationMode: .copyTo, destinationURL: try folder("out")
    ) { _ in }
    let history = try await store.loadHistory()
    let kept = try XCTUnwrap(history.first)
    XCTAssertEqual(kept.actions, preset.settled.actions)
  }
}
