import XCTest
@testable import Forge

/// What is done to a file is in the menu as round controls, always in sight:
/// it used to be a row of words folded under More.
final class DragMenuControlsTests: XCTestCase {
  func test_whatIsDoneToIt_isNotFoldedUnderMore() {
    XCTAssertFalse(AskRequest.Question.tool.isSecondary)
    XCTAssertTrue(AskRequest.Question.size.isSecondary)
    XCTAssertTrue(AskRequest.Question.privacy.isSecondary)
  }

  func test_aRoundControl_hasItsToolsDrawing() throws {
    let tool = try XCTUnwrap(Tool(word: "mute"))
    XCTAssertEqual(AskView.symbol(of: .tool(tool)), tool.kind.symbol)
    XCTAssertEqual(AskView.symbol(of: .cut), "scissors")
  }

  // MARK: - Whose controls they are

  override func tearDown() {
    DoThisTo.chosen = [:]
    super.tearDown()
  }

  func test_aKindHasTheUsualControls_untilSomebodyChooses() {
    XCTAssertEqual(DoThisTo.words(for: .image), Tool.usual[.image])
    XCTAssertEqual(Tool.usual[.image]?.count, DoThisTo.most)
    DoThisTo.chosen = [ConvertKind.image.rawValue: ["gray", "nobg"]]
    XCTAssertEqual(Tool.handy(for: .image).map(\.word), ["gray", "nobg"])
    XCTAssertEqual(DoThisTo.words(for: .video), Tool.usual[.video])
  }

  func test_everyUsualWordIsATool() {
    for words in Tool.usual.values {
      for word in words { XCTAssertNotNil(Tool(word: word), word) }
    }
    // Dividing a document is about its pages, not about time.
    XCTAssertEqual(Tool(word: "splitpages")?.family, .pages)
    XCTAssertEqual(Tool(word: "split2")?.family, .time)
  }

  func test_aControlIsTakenAway_broughtBack_andMoved() {
    let words = ["a", "b", "c", "d"]
    XCTAssertEqual(DoThisTo.removing("b", from: words), ["a", "c", "d"])
    XCTAssertEqual(DoThisTo.toggling("b", in: words), ["a", "c", "d"])
    XCTAssertEqual(DoThisTo.toggling("e", in: words), ["a", "b", "c", "d", "e"])
    XCTAssertEqual(DoThisTo.moving("a", onto: "c", in: words), ["b", "c", "a", "d"])
    XCTAssertEqual(DoThisTo.moving("d", onto: "a", in: words), ["d", "a", "b", "c"])
    XCTAssertEqual(DoThisTo.moving("a", onto: "a", in: words), words)
    XCTAssertEqual(DoThisTo.moving("x", onto: "a", in: words), words)
  }

  func test_whatWasChosen_isKeptWithTheSettings() throws {
    var settings = AppSettings()
    settings.doThisTo = [ConvertKind.audio.rawValue: ["mono"]]
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(back.doThisTo, settings.doThisTo)
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).doThisTo, [:])
  }

  func test_theGalleryHasWhatWasTakenAway() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(UUID().uuidString).png")
    let photo = ProcessableFile(url: url, fileType: .png, fileName: url.lastPathComponent, fileSize: 1, dimensions: nil)
    DoThisTo.chosen = [ConvertKind.image.rawValue: ["gray"]]
    let words = Tool.gallery(for: [photo]).map(\.word)
    XCTAssertEqual(words.first, "gray")
    XCTAssertTrue(words.contains("nobg"))
    XCTAssertEqual(words.count, Set(words).count)
    XCTAssertFalse(words.contains("mute"), "a film's tool is not offered to a photo")
  }
}
