import XCTest
@testable import Forge

/// The sign that joins a word to a name: an underscore, or whatever is chosen.
final class WordMarkTests: XCTestCase {
  override func tearDown() {
    WordMark.current = WordMark.usual
    super.tearDown()
  }

  func test_itIsAnUnderscoreUntilAnotherIsChosen() {
    XCTAssertEqual(WordMark.current, "_")
    XCTAssertEqual(AppSettings().wordMark, "_")
  }

  /// One sign, and one a name can hold without being taken for something
  /// else: no letter or number, no space, nothing a path or an extension is
  /// made with.
  func test_whatCanJoinAWordToAName() {
    for sign in ["@", "-", "+", "~", "#", "_", "!"] {
      XCTAssertEqual(WordMark.from(sign), Character(sign), sign)
    }
    for sign in ["", "ab", "@@", "a", "7", " ", ".", "/", ":", "\n", "{", "}"] {
      XCTAssertNil(WordMark.from(sign), "“\(sign)”")
    }
  }

  // MARK: - A name is read with it

  func test_aNameIsReadWithTheChosenSign() {
    WordMark.current = "@"
    let read = NameTokens.read("photo@800px@privacy.jpg")
    XCTAssertEqual(read.width, 800)
    XCTAssertEqual(read.privacy, .stripAll)
    XCTAssertEqual(read.words, ["@800px", "@privacy"])
    XCTAssertTrue(NameTokens.read("photo_800px.jpg").isEmpty, "an underscore is part of the name now")
    XCTAssertEqual(NameTokens.read("my_holiday_photo@q80.jpg").quality, 80)
  }

  func test_aToolThatWasUsedIsTakenOutOfTheName() {
    WordMark.current = "@"
    XCTAssertEqual(NameTokens.spent("my_clip@mute.mov"), "my_clip")
    XCTAssertEqual(NameTokens.answered("photo@ask", ext: "jpg"), "photo")
    XCTAssertEqual(NameTokens.widths("logo@400px@800px.png"), [400, 800])
    XCTAssertEqual(NameTokens.withoutWidths("logo@400px@800px"), "logo")
  }

  func test_aPresetsOwnWordIsJoinedWithIt() {
    WordMark.current = "@"
    var web = RulePreset(name: "Web", description: "", category: .custom)
    web.nameTrigger = "web"
    XCTAssertTrue(web.isTriggered(stem: "photo@web"))
    XCTAssertFalse(web.isTriggered(stem: "photo_web"))
    XCTAssertEqual(web.untriggered(stem: "my_photo@web"), "my_photo")
  }

  func test_aFoldersNameIsReadWithIt() {
    WordMark.current = "@"
    XCTAssertEqual(PathWords.plain("rossi@800px"), "rossi")
    XCTAssertEqual(PathWords.plain("rossi_800px"), "rossi_800px")
    XCTAssertEqual(NameTokens.read(folder: "clients@800px", for: .jpeg).width, 800)
  }

  // MARK: - And what it said is reported with it

  func test_whatWasTypedIsSaidWithTheSameSign() {
    WordMark.current = "@"
    let said = NameReport("holiday@800px@foo.jpg", before: "holiday.jpg")
    XCTAssertEqual(said.lines, ["@800px", "@foo skipped: not a word Forge knows"])
    XCTAssertEqual(said.read.width, 800)
    XCTAssertEqual(NameReport("photo@gary.jpg", before: "photo.jpg").question?.line, "@gary is not a word Forge knows. Did you mean @gray?")
    XCTAssertEqual(WordNote(word: "privcy", verdict: .readAs("privacy")).reason, "read as @privacy")
  }

  func test_aWordPutRightKeepsTheRestOfTheName() {
    WordMark.current = "@"
    let said = NameReport("my_photo@800px@gary.jpg", before: "my_photo.jpg")
    XCTAssertEqual(said.close, ["gary": ["gray"]])
    XCTAssertEqual(said.name(putting: "gray", for: "gary"), "my_photo@800px@gray.jpg")
  }

  // MARK: - Settings

  /// A settings file from before there was a choice is an underscore, and
  /// one that says something a name cannot hold is an underscore too.
  func test_theSettingIsKept_andNeverSomethingANameCannotHold() throws {
    func decoded(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
    XCTAssertEqual(try decoded("{}").mark, "_")
    XCTAssertEqual(try decoded(#"{"wordMark":"@"}"#).mark, "@")
    XCTAssertEqual(try decoded(#"{"wordMark":"ab"}"#).mark, "_")
    XCTAssertEqual(try decoded(#"{"wordMark":"."}"#).mark, "_")

    var settings = AppSettings()
    settings.wordMark = "+"
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).mark, "+")
  }

  func test_theSettingTakesEffect() {
    var settings = AppSettings()
    settings.wordMark = "@"
    settings.takeEffect()
    XCTAssertEqual(WordMark.current, "@")
    XCTAssertEqual(NameTokens.read("photo@800px.jpg").width, 800)
  }
}
