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
    XCTAssertEqual(words, ["800px", "max2MB", "q80", "privacy", "ask", "help"])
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

  // MARK: - `_help`

  func test_helpIsAskedByTheLastWordTyped() {
    XCTAssertTrue(NameTokens.asksHelp("photo_help.jpg", before: "photo.jpg"))
    XCTAssertTrue(NameTokens.asksHelp("photo_HELP.jpg", before: "photo.jpg"))
    XCTAssertTrue(NameTokens.asksHelp("my_photo_800px_help.jpg", before: "my_photo.jpg"))
    XCTAssertFalse(NameTokens.asksHelp("help.jpg", before: "photo.jpg"), "a name, and no word on it")
    XCTAssertFalse(NameTokens.asksHelp("photo_help_me.jpg", before: "photo.jpg"))
    XCTAssertFalse(NameTokens.asksHelp("photo_helper.jpg", before: "photo.jpg"))
    // It was called that already: renamed, it asks nothing new.
    XCTAssertFalse(NameTokens.asksHelp("user_help.pdf", before: "old_help.pdf"))
    // Typed onto the name it had: a download that is given its name, or a
    // file called something else altogether, asks nothing.
    XCTAssertFalse(NameTokens.asksHelp("notes_help.txt", before: "foo.part"))
    XCTAssertFalse(NameTokens.asksHelp("guide_help.jpg", before: "photo.jpg"))
    XCTAssertFalse(NameTokens.asksHelp("photo_help.png", before: "photo.jpg"))
    WordMark.current = "@"
    XCTAssertTrue(NameTokens.asksHelp("photo@help.jpg", before: "photo.jpg"))
    XCTAssertFalse(NameTokens.asksHelp("photo_help.jpg", before: "photo.jpg"))
  }

  // MARK: - Done from the list

  /// What can be done as it stands: a word with nothing in it to change
  /// first, that does something by itself.
  func test_whichWordsAreDoneAsTheyStand() {
    func entry(_ word: String) -> WordEntry? { Vocabulary.all().first { $0.word == word } }
    XCTAssertEqual(entry("mute")?.applies, true)
    XCTAssertEqual(entry("privacy")?.applies, true)
    XCTAssertEqual(entry("50pct")?.applies, false)
    XCTAssertEqual(entry("800px")?.applies, false)
    XCTAssertEqual(entry("ask")?.applies, false)
    XCTAssertEqual(entry("help")?.applies, false)
    var web = RulePreset(name: "Web JPEG", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    web.nameTrigger = "web2"
    XCTAssertEqual(Vocabulary.presets([web]).first?.applies, true, "a preset's word is whole, number and all")
  }

  func test_whatAWordFromTheListDoes() throws {
    func entry(_ word: String) throws -> WordEntry { try XCTUnwrap(Vocabulary.all().first { $0.word == word }) }
    let gray = try XCTUnwrap(Vocabulary.preset(doing: try entry("gray"), to: .png))
    XCTAssertTrue(gray.actions.contains(.tool(.gray)))
    let privacy = try XCTUnwrap(Vocabulary.preset(doing: try entry("privacy"), to: .jpeg))
    XCTAssertTrue(privacy.actions.contains(.stripMetadata(policy: .stripAll)))
    XCTAssertNil(Vocabulary.preset(doing: try entry("mute"), to: .png), "nothing to mute in a picture")
    XCTAssertNil(Vocabulary.preset(doing: try entry("800px"), to: .png), "an example")
    var web = RulePreset(name: "Web JPEG", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    web.nameTrigger = "web"
    let listed = try XCTUnwrap(Vocabulary.presets([web]).first)
    XCTAssertEqual(Vocabulary.preset(doing: listed, to: .png, presets: [web])?.id, web.id)
    // A preset is for the files it is for, whichever list its word is in.
    XCTAssertNil(Vocabulary.preset(doing: listed, to: .mp3, presets: [web]))
    // And nothing is done to what is not a kind of file Forge knows.
    XCTAssertNil(Vocabulary.preset(doing: try entry("privacy"), to: nil))
    XCTAssertNil(Vocabulary.preset(doing: try entry("privacy"), to: .folder))
  }

  // MARK: - What the Finder says is selected

  func test_whatTheFinderAnswered() {
    let list = NSAppleEventDescriptor.list()
    list.insert(NSAppleEventDescriptor(string: "/tmp/a b.png"), at: 1)
    list.insert(NSAppleEventDescriptor(string: "/tmp/folder/"), at: 2)
    XCTAssertEqual(FinderSelection.read(list, failure: nil), .files([URL(fileURLWithPath: "/tmp/a b.png"), URL(fileURLWithPath: "/tmp/folder/")]))
    XCTAssertEqual(FinderSelection.read(NSAppleEventDescriptor.list(), failure: nil), .files([]))
    // Refused in System Settings: said, and not passed off as nothing selected.
    XCTAssertEqual(FinderSelection.read(nil, failure: [NSAppleScript.errorNumber: -1743]), .refused)
    XCTAssertEqual(FinderSelection.read(nil, failure: [NSAppleScript.errorNumber: -1712]), .files([]), "the Finder took too long")
  }

  /// macOS is asked first whether Forge may, and waited for: read slowly, the
  /// question was answered after the Finder's five seconds were up, and the
  /// word was copied whatever the answer.
  func test_whatMacOSAnsweredAboutAsking() {
    XCTAssertTrue(FinderSelection.isRefusal(-1743), "not permitted")
    XCTAssertFalse(FinderSelection.isRefusal(0), "allowed")
    XCTAssertFalse(FinderSelection.isRefusal(-600), "the Finder is not running: nothing selected, and nobody refused")
  }

  // MARK: - What an answer in the menu is called

  /// Each thing the `_ask` menu offers has a word, and next time it can be
  /// typed.
  func test_theWordForAnAnswer() {
    XCTAssertEqual(Vocabulary.word(for: .bytes(2_000_000), to: .size), "max2MB")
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
