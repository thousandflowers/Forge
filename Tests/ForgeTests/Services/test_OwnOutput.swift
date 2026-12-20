import XCTest
import ImageIO
@testable import Forge

/// A watched folder whose copies land in the folder itself must not take
/// them for new arrivals: each would be converted again, and the copy of the
/// copy, without end. Forge knows them by what the conversion says it wrote,
/// remembered before the watcher hands them over. These run the real watcher,
/// so that the order of the two is what is tested, not assumed.
@MainActor
final class OwnOutputTests: BaseTestCase {

  /// Half its size every time: a second round is never "nothing to do".
  private static let half = RulePreset.make(format: .png, resize: ResizeSpec(percent: 50), category: .image)

  /// The watcher waits a second for a file to stop changing and FSEvents
  /// adds half of one: in three, a second round would have come and gone.
  private static let aSecondRound: UInt64 = 3_000_000_000

  /// The folder made, and long enough ago that its own creation is not heard
  /// once watching begins.
  private func watchedFolder() async throws -> URL {
    let home = try folder("watched")
    try await Task.sleep(nanoseconds: 1_500_000_000)
    return home
  }

  func test_aWatchedFolder_doesNotConvertWhatItWroteIntoItself() async throws {
    let home = try await watchedFolder()
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    model.savePreset(Self.half)
    model.addFolder(url: home, presetID: Self.half.id, mode: .copyTo, destination: home, subfolders: .none, converts: .everything)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    XCTAssertNil(model.lastError)
    try await Task.sleep(nanoseconds: 800_000_000)

    try drop("a.png", into: home)
    try await waitFor { model.history.count >= 1 }
    try await Task.sleep(nanoseconds: Self.aSecondRound)

    XCTAssertEqual(model.history.count, 1, "converted again from its own copy")
    XCTAssertEqual(contents(of: home).count, 2, "the original and one copy: \(contents(of: home))")
    XCTAssertEqual(widths(in: home), [200, 400], "one copy, half the size")
  }

  func test_forgeWatch_doesNotConvertWhatItWroteIntoItself() async throws {
    let home = try await watchedFolder()
    // No destination: beside the file, in the watched folder.
    let runner = WatchRunner(preset: Self.half, mode: .copyTo, destination: nil, settings: AppSettings(), persistence: store)
    let running = Task { try await runner.run(folder: MonitoredFolder(url: home, ruleId: Self.half.id, destinationMode: .copyTo)) }
    defer { running.cancel() }
    try await Task.sleep(nanoseconds: 1_200_000_000)

    try drop("a.png", into: home)
    try await waitFor { self.contents(of: home).count >= 2 }
    try await Task.sleep(nanoseconds: Self.aSecondRound)

    XCTAssertEqual(contents(of: home).count, 2, "the original and one copy: \(contents(of: home))")
    XCTAssertEqual(widths(in: home), [200, 400], "one copy, half the size")
  }

  // MARK: - Helpers

  /// Made somewhere else and moved in, the way a file is dragged there.
  private func drop(_ name: String, into place: URL) throws {
    let made = try Fixture.image(at: try folder("elsewhere").appendingPathComponent(UUID().uuidString + ".png"), width: 400, height: 300)
    try FileManager.default.moveItem(at: made, to: place.appendingPathComponent(name))
  }

  private func waitFor(_ seconds: Double = 15, _ done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
  }

  private func widths(in folder: URL) -> [Int] {
    contents(of: folder).compactMap { name in
      let url = folder.appendingPathComponent(name)
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let said = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
      return said[kCGImagePropertyPixelWidth] as? Int
    }.sorted()
  }
}
