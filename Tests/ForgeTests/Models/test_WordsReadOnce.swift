import XCTest
@testable import Forge

/// A word is read as a tool once and remembered: reading a name tries its
/// last word a few hundred ways, and a folder says the same word again.
final class WordsReadOnceTests: XCTestCase {
  func test_aWordReadTwice_isTheSameTool_andTheSameNothing() {
    XCTAssertEqual(Tool(word: "crop9x16"), .crop(.shape(9, 16)))
    XCTAssertEqual(Tool(word: "crop9x16"), .crop(.shape(9, 16)))
    XCTAssertEqual(Tool(word: "CROP9X16"), .crop(.shape(9, 16)), "the case it was typed in does not matter")
    XCTAssertNil(Tool(word: "edit"))
    XCTAssertNil(Tool(word: "edit"))
    XCTAssertEqual(Tool(word: "mark(Ada)"), .mark("Ada"), "what is written on a picture keeps its capitals")
  }

  func test_moreWordsThanAreRemembered_areStillRead() {
    for number in 0..<5000 { XCTAssertNil(Tool(word: "nothing\(number)x")) }
    XCTAssertEqual(Tool(word: "speed2x"), .speed(2))
    XCTAssertEqual(Tool(word: "split3"), .divide(.parts(3)))
  }

  func test_aNameNobodyKnowsTheLastWordOf_isSaidSoWithoutTheWait() {
    // Half a second each before the shapes were made once: ten seconds here.
    let began = Date()
    for number in 1...20 {
      XCTAssertEqual(NameReport.unread("IMG_\(number)_edit.jpg"), "_edit is not a word Forge knows.")
    }
    XCTAssertLessThan(Date().timeIntervalSince(began), 4)
  }
}
