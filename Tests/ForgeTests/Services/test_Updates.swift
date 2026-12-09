import CryptoKit
import XCTest
@testable import Forge

/// A newer Forge reaches the one that is installed only if the app asks for
/// it, the command line never does, and the feed a release writes is one the
/// app's own key vouches for.
final class UpdatesTests: BaseTestCase {

  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  @MainActor
  func test_onlyTheAppWithAFeedIsOfferedUpdates() {
    let withFeed: [String: Any] = [Updates.feedKey: "https://example.com/appcast.xml"]

    XCTAssertTrue(Updates.isOffered(isCommandLine: false, info: withFeed))
    XCTAssertFalse(Updates.isOffered(isCommandLine: true, info: withFeed), "the forge command would start the updater")
    XCTAssertFalse(Updates.isOffered(isCommandLine: false, info: [:]), "a binary outside the app would ask a feed it does not have")
    XCTAssertNil(Updates.shared, "the updater was started under the tests")
  }

  func test_theFeedNamesTheVersionAndTheDiskImage_signedForTheAppsKey() throws {
    let key = Curve25519.Signing.PrivateKey()
    let image = path("Forge-9.8.7.dmg")
    let bytes = Data("signed the way a disk image is".utf8)
    try bytes.write(to: image)
    try info(version: "9.8.7", key: key.publicKey).write(to: path("Info.plist"))

    let run = try makeAppcast(image: image, version: "9.8.7", signingWith: key)

    XCTAssertEqual(run.status, 0, run.said)
    let feed = try XMLDocument(contentsOf: path("appcast.xml"))
    let item = try XCTUnwrap(feed.rootElement()?.elements(forName: "channel").first?.elements(forName: "item").first)
    XCTAssertEqual(item.elements(forName: "sparkle:version").first?.stringValue, "9.8.7")
    XCTAssertEqual(item.elements(forName: "sparkle:minimumSystemVersion").first?.stringValue, "13.0")
    let enclosure = try XCTUnwrap(item.elements(forName: "enclosure").first)
    XCTAssertEqual(
      enclosure.attribute(forName: "url")?.stringValue,
      "https://github.com/thousandflowers/Forge/releases/download/v9.8.7/Forge-9.8.7.dmg"
    )
    XCTAssertEqual(enclosure.attribute(forName: "length")?.stringValue, "\(bytes.count)")
    let signature = try XCTUnwrap(enclosure.attribute(forName: "sparkle:edSignature")?.stringValue.flatMap { Data(base64Encoded: $0) })
    XCTAssertTrue(key.publicKey.isValidSignature(signature, for: bytes), "the app would refuse this update")
  }

  /// The secret on GitHub and the key in Info.plist are kept in two places.
  /// A release whose two halves do not match is stopped, not published.
  func test_aFeedSignedWithAKeyThatIsNotTheApps_isNotWritten() throws {
    let image = path("Forge-9.8.7.dmg")
    try Data("signed the way a disk image is".utf8).write(to: image)
    try info(version: "9.8.7", key: Curve25519.Signing.PrivateKey().publicKey).write(to: path("Info.plist"))

    let run = try makeAppcast(image: image, version: "9.8.7", signingWith: Curve25519.Signing.PrivateKey())

    XCTAssertNotEqual(run.status, 0)
    XCTAssertTrue(run.said.contains("SUPublicEDKey"), run.said)
    XCTAssertFalse(exists(path("appcast.xml")))
  }

  /// What `Scripts/build_app.sh` writes, as far as the feed reads it.
  private func info(version: String, key: Curve25519.Signing.PublicKey) throws -> Data {
    let said = ["CFBundleVersion": version, "LSMinimumSystemVersion": "13.0", "SUPublicEDKey": key.rawRepresentation.base64EncodedString()]
    return try PropertyListSerialization.data(fromPropertyList: said, format: .xml, options: 0)
  }

  private func makeAppcast(image: URL, version: String, signingWith key: Curve25519.Signing.PrivateKey) throws -> (status: Int32, said: String) {
    let tool = Self.root.appendingPathComponent(".build/artifacts/sparkle/Sparkle/bin/sign_update")
    try XCTSkipUnless(exists(tool), "Sparkle's sign_update is not in .build: this is checked by `swift test`")

    let process = Process()
    process.executableURL = Self.root.appendingPathComponent("Scripts/make_appcast.sh")
    process.arguments = [image.path, path("Info.plist").path, path("appcast.xml").path]
    process.environment = ProcessInfo.processInfo.environment.merging([
      "FORGE_VERSION": version,
      "SPARKLE_ED_PRIVATE_KEY": key.rawRepresentation.base64EncodedString(),
      "GITHUB_REPOSITORY": "thousandflowers/Forge",
    ]) { _, new in new }
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return (process.terminationStatus, said)
  }
}
