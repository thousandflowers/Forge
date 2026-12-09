import ImageIO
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

  // MARK: - 5: the words in a file's name are an instruction on their own

  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  /// `forge convert holiday_800px.jpg` said there was nothing to do, unless
  /// some `--to` was added beside it.
  func test_aNameThatSaysSomethingIsEnough() async throws {
    let source = try Fixture.image(at: path("holiday_800px.jpg"), width: 1600, height: 1200)
    let out = path("out")
    let failed = try await run([source.path, "--out", out.path], files: [source.path])
    XCTAssertEqual(failed, 0)
    let made = try XCTUnwrap(contents(of: out).first)
    XCTAssertEqual(width(of: out.appendingPathComponent(made)), 800)
  }

  /// Among files whose names say something, one whose name says nothing is
  /// passed over and said, not a reason to refuse them all.
  func test_aFileWhoseNameSaysNothingIsPassedOverAmongOthers() async throws {
    let named = try Fixture.image(at: path("holiday_800px.jpg"), width: 1600, height: 1200)
    let plain = try Fixture.image(at: path("plain.jpg"), width: 1600, height: 1200)
    let out = path("out")
    let failed = try await run([named.path, plain.path, "--out", out.path], files: [named.path, plain.path])
    XCTAssertEqual(failed, 0)
    XCTAssertEqual(contents(of: out).count, 1)
  }

  /// With neither options nor words, the error says a name would do too.
  func test_nothingAskedSaysTheNameCanAsk() async throws {
    let plain = try Fixture.image(at: path("plain.jpg"), width: 64, height: 64)
    do {
      _ = try await run([plain.path], files: [plain.path])
      XCTFail("nothing was asked")
    } catch {
      XCTAssertTrue("\(error)".contains("or put a word in the file's name, like photo_800px.jpg"), "\(error)")
    }
  }

  /// The help as one line: it is wrapped to the width of a terminal.
  private var help: String {
    ForgeCommand.Convert.helpMessage(columns: 10_000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
