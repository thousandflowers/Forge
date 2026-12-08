import XCTest

/// Every size Forge shows is written the same way, in English (3.8 MB), on a
/// Mac set to any language: through `Int64.sizeText`. A size written into a
/// file name is the one place left to the Mac's own way of writing it.
final class SizesInEnglishTests: XCTestCase {
  private static let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/Forge")
  /// Where the Mac's way is meant: the one formatter all the others go
  /// through, and names of files.
  private static let allowed: Set<String> = ["DesignSystem.swift", "NameTemplate.swift"]

  func test_noSizeOnScreenIsWrittenTheMacsWay() throws {
    let files = try XCTUnwrap(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
      .compactMap { $0 as? URL }
      .filter { $0.pathExtension == "swift" && !Self.allowed.contains($0.lastPathComponent) }
    XCTAssertGreaterThan(files.count, 100, "the sources were not found")
    let local = try files.filter { file in
      let text = try String(contentsOf: file, encoding: .utf8)
      return text.contains("ByteCountFormatter") || text.contains(".byteCount(style:")
    }.map(\.lastPathComponent)
    XCTAssertEqual(local, [], "a size written the Mac's way: use sizeText")
  }
}
