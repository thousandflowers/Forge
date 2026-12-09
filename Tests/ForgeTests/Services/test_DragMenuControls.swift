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
}
