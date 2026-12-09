import XCTest

/// One thing has one name across the app. A name retired for another must not
/// come back on screen: each is listed with the one that replaced it.
final class OneWordForOneThingTests: XCTestCase {
  private static let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/Forge")

  /// Retired, and what is said instead.
  private static let retired = [
    "\"Recent\"": "History, as the window calls it",
    "\"Replace file\"": "Replace the original",
    "\"Replace files\"": "Replace the originals",
    "Delete the copy": "Remove, as its button says",
    "any lighter": "smaller: a lighter picture is a brighter one",
    "Nothing ticked": "checked",
    "monitored folders": "watched folders",
    "\"Save as a preset\"": "Save as preset",
    "\"Choose destination…\"": "Choose folder…",
    // "Goes to" is one pop-up, named by the file, as the Save panel's "Where:".
    "Beside the original": "Next to the original",
    "\"Another folder\"": "Choose folder…",
    "Make lighter": "Compress",
    "\"Pixellate\"": "Pixelate",
    // A button in a window capitalises its first word only.
    "Save a Copy": "Save a copy",
    "Cut Again": "Cut again",
    "Try Again": "Try again",
    "Cover and Save": "Cover and save",
    "Add Password": "Add password",
    // Nobody calls it that: what is kept or taken out is the author and the location.
    " metadata\"": "author and location",
    " metadata ": "author and location",
    " metadata.": "author and location",
    "\"Metadata": "Author and location",
  ]

  func test_aRetiredNameIsNotShown() throws {
    let files = try XCTUnwrap(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
      .compactMap { $0 as? URL }
      .filter { $0.pathExtension == "swift" }
    XCTAssertGreaterThan(files.count, 100, "the sources were not found")
    let found = try files.flatMap { file in
      try String(contentsOf: file, encoding: .utf8)
        .split(separator: "\n")
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .flatMap { line in Self.retired.keys.filter { line.contains($0) }.map { "\(file.lastPathComponent): \($0) → \(Self.retired[$0]!)" } }
    }
    XCTAssertEqual(found, [], "a retired name is back")
  }
}
