import XCTest
@testable import Forge

/// How what came of a conversion is shown: a setting with four answers, and
/// what each one shows of which card.
@MainActor
final class ResultStyleTests: XCTestCase {
  private func card(
    _ name: String = "holiday_800px.jpg", words: [WordNote] = [], lines: [String] = [], note: String? = nil,
    failure: String? = nil, choices: [ResultCard.Choice] = [], source: URL? = nil
  ) -> ResultCard {
    ResultCard(
      title: name, file: URL(fileURLWithPath: "/x/\(name)"), before: 2, after: 1, note: note, failure: failure,
      source: source, lines: lines, words: words, choices: choices, undo: { true }
    )
  }

  private let done = WordNote(word: "800px", verdict: .done)
  private let passedOver = WordNote(word: "gray", verdict: .unknown)

  override func tearDown() {
    WordMark.current = WordMark.usual
    super.tearDown()
  }

  // MARK: - The setting

  func test_byDefault_onlyWhatIsNotDoneIsShown() {
    XCTAssertEqual(AppSettings().resultStyle, .whenNotDone)
  }

  func test_theChoiceIsKept() throws {
    var settings = AppSettings()
    settings.resultStyle = .notch
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(back.resultStyle, .notch)
  }

  /// Settings with no word on it were written by 0.3.2, which showed a line
  /// in the corner: whoever upgrades keeps it. Only a new Mac starts quiet.
  func test_settingsFromBefore_keepTheCornerCard() throws {
    let back = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"dragMenu":true}"#.utf8))
    XCTAssertEqual(back.resultStyle, .corner)
  }

  func test_noSettingsAtAll_startsQuiet() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "forge.test.\(UUID().uuidString)"))
    XCTAssertEqual(AppSettings.load(from: defaults).resultStyle, .whenNotDone)
  }

  func test_aStoredStyle_isItself() throws {
    for style in AppSettings.ResultStyle.allCases {
      let json = Data(#"{"resultStyle":"\#(style.rawValue)"}"#.utf8)
      XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: json).resultStyle, style)
    }
  }

  func test_everyChoiceSaysWhatItIs() {
    let titles = AppSettings.ResultStyle.allCases.map(\.title)
    XCTAssertEqual(Set(titles).count, titles.count)
    XCTAssertFalse(titles.contains(""))
  }

  // MARK: - What is done

  func test_aCardWhoseWordsWereAllDone_isAllDone() {
    XCTAssertTrue(card(words: [done], lines: ["_800px"]).isAllDone)
    XCTAssertTrue(card().isAllDone, "converted, with nothing asked by name")
  }

  func test_aWordPassedOver_aFailure_aNote_aQuestion_orSomethingToRead_isNot() {
    XCTAssertFalse(card(words: [done, passedOver]).isAllDone)
    XCTAssertFalse(card(failure: "It is read-only.").isAllDone)
    XCTAssertFalse(card(note: "Not a picture").isAllDone)
    XCTAssertFalse(card(choices: [.init(title: "Yes", act: {})]).isAllDone)
    XCTAssertFalse(card(lines: ["Words you can type: _jpg _800px"]).isAllDone)
  }

  // MARK: - Which card is shown, and where

  func test_onlyWhenNotDone_hidesWhatIsAllDone_andShowsTheRest() {
    let style = AppSettings.ResultStyle.whenNotDone
    XCTAssertFalse(style.shows(card(words: [done])))
    XCTAssertTrue(style.shows(card(words: [done, passedOver])))
    XCTAssertTrue(style.shows(card(failure: "No room.")))
  }

  func test_theOtherStyles_showEveryCard() {
    for style in AppSettings.ResultStyle.allCases where style != .whenNotDone {
      XCTAssertTrue(style.shows(card(words: [done])), "\(style)")
    }
  }

  func test_aQuestionOrSomethingToRead_isAlwaysInTheCorner() {
    let question = card(choices: [.init(title: "Yes", act: {})]), help = card(lines: ["_jpg _png"])
    for style in AppSettings.ResultStyle.allCases {
      XCTAssertEqual(style.place(of: question), .corner, "\(style)")
      XCTAssertEqual(style.place(of: help), .corner, "\(style)")
    }
  }

  func test_whatCameOfAConversion_isWhereTheStyleSays() {
    let outcome = card(words: [done, passedOver], lines: ["_800px", "_gray skipped"])
    XCTAssertEqual(AppSettings.ResultStyle.corner.place(of: outcome), .corner)
    XCTAssertEqual(AppSettings.ResultStyle.nearFile.place(of: outcome), .nearFile)
    XCTAssertEqual(AppSettings.ResultStyle.notch.place(of: outcome), .notch)
    XCTAssertEqual(AppSettings.ResultStyle.whenNotDone.place(of: outcome), .corner)
    XCTAssertEqual(AppSettings.ResultStyle.nearFile.place(of: card(failure: "No room.")), .nearFile)
  }

  // MARK: - The tags

  func test_theTags_areTheWordsAsTyped_withTheSignInForce() {
    WordMark.current = "-"
    let tags = card(words: [done, passedOver]).tags
    XCTAssertEqual(tags.map(\.text), ["-800px", "-gray"])
    XCTAssertEqual(tags.map(\.isDone), [true, false])
    XCTAssertEqual(tags.map(\.reason), [nil, "not a word Forge knows"])
  }

  func test_withNoWords_aNewExtensionIsTheTag() {
    let tags = card("photo.jpg", source: URL(fileURLWithPath: "/x/photo.png")).tags
    XCTAssertEqual(tags.map(\.text), [".jpg"])
    XCTAssertEqual(tags.map(\.isDone), [true])
  }

  func test_aWordThatChangedTheExtension_isNotSaidTwice() {
    let tags = card("photo.jpg", words: [WordNote(word: "jpg", verdict: .done)], source: URL(fileURLWithPath: "/x/photo_jpg.png")).tags
    XCTAssertEqual(tags.map(\.text), ["_jpg"])
  }

  func test_theSameExtension_andNoWords_isNoTag() {
    XCTAssertEqual(card("a.png", source: URL(fileURLWithPath: "/x/a.png")).tags.map(\.text), [])
    XCTAssertEqual(card("Copied picture").tags.map(\.text), [])
  }

  func test_whatIsNotDone_isSaidWithWhy() {
    XCTAssertEqual(card(words: [done, passedOver]).notDone.map(\.text), ["_gray"])
    let failed = card("notes.md", failure: "Markdown can't become an MP4.")
    XCTAssertEqual(failed.notDone.map(\.text), ["notes.md"])
    XCTAssertEqual(failed.notDone.map(\.reason), ["Markdown can't become an MP4."])
    let kept = card("Kept as a.png", note: "A picture can't become a PDF.")
    XCTAssertEqual(kept.notDone.map(\.reason), ["A picture can't become a PDF."])
  }

  // MARK: - Next to the file, when the file is not found

  func test_whereTheFileIsNotFound_theCornerUnlessThePointerIsAskedFor() throws {
    XCTAssertEqual(AppSettings().nearFileFallback, .corner)
    let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    XCTAssertEqual(old.nearFileFallback, .corner, "settings from before say nothing of it")
    var settings = AppSettings()
    settings.nearFileFallback = .pointer
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).nearFileFallback, .pointer)
  }

  func test_theSpot_isTheFileOnlyWithTheFinderInFrontAndTheFileFound() {
    let icon = NSRect(x: 10, y: 20, width: 64, height: 64)
    for fallback in AppSettings.NearFileFallback.allCases {
      XCTAssertEqual(fallback.spot(finderInFront: true, icon: icon), .file(icon))
      let elsewhere: AppSettings.NearFileSpot = fallback == .corner ? .corner : .pointer
      XCTAssertEqual(fallback.spot(finderInFront: false, icon: nil), elsewhere, "the Finder not in front")
      XCTAssertEqual(fallback.spot(finderInFront: true, icon: nil), elsewhere, "the icon not found, or no Accessibility")
      XCTAssertEqual(fallback.spot(finderInFront: false, icon: icon), elsewhere)
    }
  }

  func test_notFound_theCardGoesToTheCornerWithItsUndo_orBesideThePointer() {
    let center = ResultCenter(shows: false)
    center.style = .nearFile
    center.finderInFront = { false }
    let cornered = card(words: [done])
    center.show(cornered)
    XCTAssertEqual(center.shown(in: .corner).map(\.id), [cornered.id])
    XCTAssertTrue(center.shown(in: .nearFile).isEmpty)
    XCTAssertTrue(cornered.hasUndo)

    center.nearFileFallback = .pointer
    let besidePointer = card("b_800px.jpg", words: [done])
    center.show(besidePointer)
    XCTAssertEqual(center.shown(in: .nearFile).map(\.id), [besidePointer.id])
    XCTAssertEqual(center.shown(in: .corner).map(\.id), [cornered.id], "the one before stays where it went")

    center.finderInFront = { true }
    let found = card("c_800px.jpg", words: [done])
    center.show(found)
    XCTAssertEqual(center.shown(in: .nearFile).last?.id, found.id)
  }
}
