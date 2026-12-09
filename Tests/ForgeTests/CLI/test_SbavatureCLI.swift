import XCTest
import ArgumentParser
@testable import Forge

/// What the command line said or did that a person could not rely on, found by
/// using it as one would (sbavature, 2026-12-09).
final class SbavatureCLITests: BaseTestCase {

  private func command(_ arguments: [String]) throws -> ForgeCommand.Convert {
    try ForgeCommand.Convert.parse(arguments)
  }

  private func run(_ arguments: [String], files: [String]) async throws -> Int {
    try await command(arguments).convert(files: files, saved: [], persistence: store)
  }

  // MARK: - 1: an original a move takes away goes to the Trash

  /// `--move` deleted the original outright: not in the folder, not in the
  /// Trash, not in Backups.
  func test_aMovedOriginalGoesToTheTrash() async throws {
    let source = try Fixture.image(at: path("c.jpg"), width: 40, height: 30)
    let out = path("dir")
    let failed = try await run([source.path, "--to", "png", "--move", "--out", out.path], files: [source.path])
    XCTAssertEqual(failed, 0)
    XCTAssertFalse(exists(source), "it is moved")
    XCTAssertEqual(contents(of: out), ["c.png"])
    XCTAssertEqual(contents(of: try XCTUnwrap(store.trashFolder)), ["c.jpg"], "and the original can be found again")
  }

  func test_theHelpSaysWhereAMovedOriginalGoes() {
    XCTAssertTrue(help.contains("Remove the originals after converting (they go to the Trash)"), help)
  }

  /// The help as one line: it is wrapped to the width of a terminal.
  private var help: String {
    ForgeCommand.Convert.helpMessage(columns: 10_000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
