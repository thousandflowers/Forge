import UniformTypeIdentifiers
import XCTest
@testable import Forge

/// The list of words: what `_help`, the menu bar and the README show. It is
/// held to the parser, so that nothing is listed that a name cannot say.
final class VocabularyTests: XCTestCase {
  override func tearDown() {
    WordMark.current = WordMark.usual
    super.tearDown()
  }

  func test_everyWordListedIsOneTheParserReads() {
    for entry in Vocabulary.all() {
      let isRead = Tool(word: entry.word) != nil || NameTokens.word(entry.word, for: .jpeg) != nil || entry.word == NameTokens.help
      XCTAssertTrue(isRead, "\(entry.word) is listed and no name can say it")
      XCTAssertFalse(entry.does.isEmpty, entry.word)
    }
  }

  func test_everyKindOfToolIsListed() {
    let listed = Set(Vocabulary.tools.compactMap { Tool(word: $0.word)?.kind })
    XCTAssertEqual(Tool.Kind.allCases.filter { !listed.contains($0) }.map(\.rawValue), [])
  }

  /// A tool is listed for the kinds of file it is done to: the same ones
  /// that decide whether a word in a name is passed over.
  func test_aToolIsListedForTheFilesItIsDoneTo() throws {
    for entry in Vocabulary.tools {
      XCTAssertEqual(entry.kinds, try XCTUnwrap(Tool(word: entry.word)).kind.kinds, entry.word)
    }
  }

  func test_theWordsThatAreNotTools() {
    let words = Vocabulary.general.map(\.word)
    XCTAssertEqual(words, ["800px", "2MB", "q80", "privacy", "ask", "help"])
    let width = Vocabulary.general[0]
    XCTAssertEqual(width.kinds, Set(ConvertKind.allCases.filter(\.supportsResize)))
    XCTAssertTrue(Vocabulary.general[4].kinds.isEmpty, "any file can ask")
  }

  func test_noWordIsListedTwice() {
    let words = Vocabulary.all().map(\.word)
    XCTAssertEqual(words.count, Set(words).count)
  }

  func test_theWordsForOneKindOfFile() {
    let sound = Vocabulary.words(for: .audio).map(\.word)
    XCTAssertTrue(sound.contains("normalize"))
    XCTAssertTrue(sound.contains("privacy"))
    XCTAssertTrue(sound.contains("help"))
    XCTAssertFalse(sound.contains("nobg"))
    XCTAssertFalse(sound.contains("800px"))
    let pictures = Vocabulary.words(for: .image).map(\.word)
    XCTAssertTrue(pictures.contains("1x"))
    XCTAssertTrue(pictures.contains("800px"))
    XCTAssertFalse(pictures.contains("mute"))
    XCTAssertEqual(Vocabulary.words(for: nil).count, Vocabulary.all().count)
  }

  /// With a number in it a word is an example: `_800px` as it stands is
  /// seldom the width that is wanted.
  func test_aWordWithANumberIsAnExample() {
    func entry(_ word: String) -> WordEntry? { Vocabulary.all().first { $0.word == word } }
    XCTAssertEqual(entry("800px")?.hasNumber, true)
    XCTAssertEqual(entry("speed2x")?.hasNumber, true)
    XCTAssertEqual(entry("mute")?.hasNumber, false)
    XCTAssertEqual(entry("privacy")?.hasNumber, false)
  }

  /// A preset's own word is a word like the others.
  func test_aPresetsWordIsListedWithItsName() {
    var web = RulePreset(name: "Web JPEG", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    web.nameTrigger = "web"
    let plain = RulePreset(name: "No word", description: "", category: .image)
    let listed = Vocabulary.all(presets: [web, plain])
    let entry = listed.first { $0.word == "web" }
    XCTAssertEqual(entry?.does, "Web JPEG")
    XCTAssertEqual(listed.count, Vocabulary.all().count + 1)
    XCTAssertTrue(Vocabulary.words(for: .image, presets: [web]).contains { $0.word == "web" })
    XCTAssertFalse(Vocabulary.words(for: .audio, presets: [web]).contains { $0.word == "web" })
  }

  func test_aWordIsWrittenWithTheChosenSign() {
    let mute = Vocabulary.all().first { $0.word == "mute" }
    XCTAssertEqual(mute?.written, "_mute")
    WordMark.current = "@"
    XCTAssertEqual(mute?.written, "@mute")
  }

  // MARK: - What an answer in the menu is called

  /// Each thing the `_ask` menu offers has a word, and next time it can be
  /// typed.
  func test_theWordForAnAnswer() {
    XCTAssertEqual(Vocabulary.word(for: .bytes(2_000_000), to: .size), "2MB")
    XCTAssertEqual(Vocabulary.word(for: .number(800), to: .width), "800px")
    XCTAssertEqual(Vocabulary.word(for: .number(80), to: .quality), "q80")
    XCTAssertEqual(Vocabulary.word(for: .tool(.mute), to: .tool), "mute")
    XCTAssertEqual(Vocabulary.word(for: .tool(.scale(50)), to: .tool), "50pct")
    XCTAssertNil(Vocabulary.word(for: .cut, to: .tool))
    XCTAssertNil(Vocabulary.word(for: .flag(true), to: .size))
  }

  /// And what it says is what the parser reads back.
  func test_theWordForAnAnswerIsRead() {
    XCTAssertEqual(NameTokens.read("a_\(Vocabulary.word(for: .bytes(500_000), to: .size) ?? "").jpg").ceiling, 500_000)
    XCTAssertEqual(NameTokens.read("a_\(Vocabulary.word(for: .number(1080), to: .width) ?? "").jpg").width, 1080)
    XCTAssertEqual(NameTokens.read("a_\(Vocabulary.word(for: .number(92), to: .quality) ?? "").jpg").quality, 92)
  }
}
