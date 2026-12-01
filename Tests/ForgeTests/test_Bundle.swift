import XCTest
@testable import Forge

/// What ships beside the code, held to the code.
final class BundleTests: XCTestCase {

  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  private func text(_ path: String) throws -> String {
    try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
  }

  /// macOS asks before Forge reads these places, and shows what the app says
  /// it wants them for. With the key missing it asks all the same and says
  /// nothing, which is the sheet nobody trusts.
  func test_everyPlaceMacOSAsksAboutIsExplained() throws {
    let plist = try text("Scripts/build_app.sh")
    let asked = ["Desktop", "Documents", "Downloads"].map { "NS\($0)FolderUsageDescription" }
      + ["NSRemovableVolumesUsageDescription", "NSNetworkVolumesUsageDescription", "NSSpeechRecognitionUsageDescription"]
    for key in asked {
      let said = try XCTUnwrap(
        plist.firstMatch(of: try Regex("<key>\(key)</key>\\s*<string>([^<]+)</string>"))?.output[1].substring,
        "\(key) is not in the Info.plist that build_app.sh writes"
      )
      XCTAssertGreaterThan(said.count, 40, "\(key) says too little to be an explanation: \(said)")
    }
  }

  /// Every tool the Toolbox can fetch is in the notices, at the version this
  /// Mac would get and under the licence the download window states.
  func test_everyToolThatCanBeFetchedIsInTheNotices() throws {
    let notices = try text("THIRD_PARTY_NOTICES.md")
    XCTAssertFalse(Toolbox.releases.isEmpty)
    for (name, release) in Toolbox.releases {
      let row = try XCTUnwrap(
        notices.split(separator: "\n").first { $0.hasPrefix("| ") && $0.localizedCaseInsensitiveContains(name) },
        "\(name) can be fetched and is not in THIRD_PARTY_NOTICES.md"
      )
      XCTAssertTrue(row.contains(release.version), "\(name) is fetched at \(release.version); the notices say otherwise: \(row)")
      XCTAssertTrue(row.contains(release.licence), "\(name) is offered as \(release.licence); the notices say otherwise: \(row)")
      XCTAssertTrue(row.contains(release.build.url.host ?? "?"), "\(name) comes from \(release.build.url.host ?? "?"); the notices say otherwise: \(row)")
    }
  }

  /// `forge`, installed as a link somewhere on the PATH, is still the app it
  /// points into, and says that app's version.
  func test_aLinkToTheToolSaysTheAppsVersion() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("forge-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let contents = root.appendingPathComponent("Forge.app/Contents")
    try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    let executable = contents.appendingPathComponent("MacOS/Forge")
    FileManager.default.createFile(atPath: executable.path, contents: Data())
    try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "9.8.7"], format: .xml, options: 0)
      .write(to: contents.appendingPathComponent("Info.plist"))
    let bin = root.appendingPathComponent("bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let link = bin.appendingPathComponent("forge")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: executable)

    XCTAssertEqual(Bundle.version(ofBundleHolding: link), "9.8.7")
    XCTAssertEqual(Bundle.version(ofBundleHolding: executable), "9.8.7")
    XCTAssertNil(Bundle.version(ofBundleHolding: bin.appendingPathComponent("nothing")))
  }

  /// The one library compiled in is named, from the version the package asks for.
  func test_theLibraryCompiledInIsInTheNotices() throws {
    let package = try text("Package.swift")
    let version = try XCTUnwrap(package.firstMatch(of: #/swift-argument-parser[^\n]*?(\d+\.\d+\.\d+)/#)?.output.1)
    XCTAssertTrue(try text("THIRD_PARTY_NOTICES.md").contains("| \(version) or later"), "swift-argument-parser from \(version) is not in the notices")
  }
}
