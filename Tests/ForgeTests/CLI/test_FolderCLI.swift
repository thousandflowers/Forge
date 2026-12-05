import XCTest
import ArgumentParser
@testable import Forge

/// A folder given to `forge convert` and to the MCP server's `convert`.
final class FolderCommandTests: BaseTestCase {

  private func delivery() throws -> URL {
    let root = try folder("delivery_100px")
    try Fixture.image(at: root.appendingPathComponent("photo.png"), width: 400, height: 200)
    try Data("{}".utf8).write(to: root.appendingPathComponent("notes.json"))
    return root
  }

  func testADryRunConvertsNothingAndWritesNothing() async throws {
    let root = try delivery()
    let failed = try await ForgeCommand.Convert.parse([root.path, "--dry-run"]).convert(folders: [root.path], saved: [])
    XCTAssertEqual(failed, 0)
    XCTAssertEqual(contents(of: workspace), ["delivery_100px"], "no “(Forge)” folder is made")
    XCTAssertEqual(contents(of: root), ["notes.json", "photo.png"])
  }

  func testAFolderIsNeverConvertedInPlace() async throws {
    let root = try delivery()
    for flag in [["--overwrite"], ["--move", "--out", path("x").path]] {
      do {
        _ = try await ForgeCommand.Convert.parse([root.path] + flag).convert(folders: [root.path], saved: [])
        XCTFail("\(flag) was taken for a folder")
      } catch {
        XCTAssertTrue("\(error)".contains("never converted in place"), "\(error)")
      }
    }
  }

  func testAFolderThatAsksNothingIsAFailureNotACopy() async throws {
    let root = try folder("photos")
    try Fixture.image(at: root.appendingPathComponent("a.png"), width: 64, height: 64)
    let failed = try await ForgeCommand.Convert.parse([root.path]).convert(folders: [root.path], saved: [])
    XCTAssertEqual(failed, 1)
    XCTAssertEqual(contents(of: workspace), ["photos"])
  }

  /// A file left over the size the folder asks for is a failure to whoever
  /// runs the command, as it is for one file.
  func testAFolderWithAFileOverTheSizeAskedForFails() async throws {
    let root = try folder("upload_2KB")
    try Fixture.noise(at: root.appendingPathComponent("photo.png"), width: 400, height: 300)
    let failed = try await ForgeCommand.Convert.parse([root.path, "--quiet"]).convert(folders: [root.path], saved: [], persistence: store)
    XCTAssertEqual(failed, 1)
    XCTAssertEqual(contents(of: path("upload (Forge)")), ["photo.png"], "and the folder is whole all the same")
    // Written down in the store it was given: left to choose, it wrote into
    // the History of whoever ran the tests.
    let written = try await store.loadHistory()
    XCTAssertEqual(written.map(\.status), [.failed])
  }

  // MARK: - MCP

  private func call(_ arguments: [String: Any]) async throws -> (text: String, isError: Bool) {
    let server = MCPServer(presets: { [] }, coordinator: coordinator())
    let answer = await server.answer(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "convert", "arguments": arguments]])
    let result = try XCTUnwrap(answer?["result"] as? [String: Any])
    return (try XCTUnwrap((result["content"] as? [[String: String]])?.first?["text"]), try XCTUnwrap(result["isError"] as? Bool))
  }

  /// None of it done is not an answer, for a folder as for files.
  func testTheAssistantIsToldWhenNothingInAFolderCouldBeMadeSmallEnough() async throws {
    let root = try folder("upload_2KB")
    try Fixture.noise(at: root.appendingPathComponent("photo.png"), width: 400, height: 300)
    let made = try await call(["files": [root.path]])
    XCTAssertTrue(made.isError, made.text)
    XCTAssertTrue(made.text.contains("over the size asked for"), made.text)
    XCTAssertTrue(made.text.contains("photo.png under"), made.text)
  }

  func testTheAssistantCanConvertAFolder() async throws {
    let root = try delivery()
    let planned = try await call(["files": [root.path], "dryRun": true])
    XCTAssertFalse(planned.isError, planned.text)
    XCTAssertTrue(planned.text.hasSuffix("2 files: 1 data file copied unchanged · 1 image → _100px"), planned.text)
    XCTAssertFalse(exists(path("delivery (Forge)")), "a dry run makes nothing")

    let made = try await call(["files": [root.path]])
    XCTAssertFalse(made.isError, made.text)
    let out = path("delivery (Forge)")
    XCTAssertEqual(made.text.components(separatedBy: "\n").first, out.standardizedFileURL.path)
    XCTAssertEqual(contents(of: out), ["notes.json", "photo-100.png"])
  }

  func testAFileAloneStillNeedsToBeTold() async throws {
    let root = try delivery()
    let made = try await call(["files": [root.appendingPathComponent("photo.png").path]])
    XCTAssertTrue(made.isError)
    XCTAssertTrue(made.text.contains("Say what to do"), made.text)
  }
}
