import XCTest
import UniformTypeIdentifiers
@testable import Forge

final class PathWordsTests: XCTestCase {
  private typealias Read = NameTokens.Read
  private let root = URL(fileURLWithPath: "/Users/someone/Desktop_privacy/clients_q80")

  private func preset(_ name: String, word: String, for category: PresetCategory = .image) -> RulePreset {
    var preset = RulePreset(name: name, description: "", category: category)
    preset.nameTrigger = word
    return preset
  }

  // MARK: - The one place a conflict is settled

  func testTheNearerWordWins() {
    XCTAssertEqual(Read.resolving([Read(quality: 80), Read(quality: 60)]).quality, 60)
    XCTAssertEqual(Read.resolving([Read(ceiling: 10_000_000), Read(ceiling: 5_000_000)]).ceiling, 5_000_000)
    XCTAssertEqual(Read.resolving([Read(width: 800), Read()]).width, 800, "a nearer layer that says nothing changes nothing")
  }

  func testANearerToolReplacesOnlyOneOfItsSlot() {
    let read = Read.resolving([Read(tools: [.mute, .turn(.right)]), Read(tools: [.turn(.half)])])
    XCTAssertEqual(read.tools, [.mute, .turn(.half)])
  }

  func testInOneNameTheWordFurtherRightWins() {
    XCTAssertEqual(NameTokens.read("photo_q80_q60.jpg").quality, 60)
    XCTAssertEqual(NameTokens.read("photo_10MB_5MB.jpg").ceiling, 5_000_000)
    XCTAssertEqual(NameTokens.read("clip_rotate90_rotate180.mov").tools, [.turn(.half)])
  }

  func testAFileInAFolderTakesItsOwnWordOverTheFolders() throws {
    let file = root.appendingPathComponent("photo_q60.jpg")
    guard case .run(let preset) = Arrival.of(file, folderPreset: nil, presets: [], onlyWhenRenamed: false, in: PathWords(file: file, root: root)) else {
      return XCTFail("a folder that says something is listened to")
    }
    XCTAssertEqual(preset.inherited.quality, 80)
    let chain = NameTokens.applying(to: NameTokens.applying(preset.inherited, to: [], of: .jpeg), from: file.lastPathComponent)
    XCTAssertEqual(chain, [.quality(level: 60)])
  }

  // MARK: - Along the way, and only from the folder dropped down

  func testTheWordsOfEveryFolderAddUp() {
    let file = URL(fileURLWithPath: "/tmp/clients_privacy/rossi_800px/photo.heic")
    let read = PathWords(file: file, root: URL(fileURLWithPath: "/tmp/clients_privacy")).read(for: .heic)
    XCTAssertEqual(read.privacy, .stripAll)
    XCTAssertEqual(read.width, 800)
  }

  func testTheFoldersAboveTheOneDroppedNeverCount() {
    let words = PathWords(file: root.appendingPathComponent("a/photo.jpg"), root: root)
    XCTAssertEqual(words.folders, ["clients_q80", "a"])
    XCTAssertNil(words.read(for: .jpeg).privacy, "Desktop_privacy is above the folder dropped")
    XCTAssertEqual(words.read(for: .jpeg).quality, 80)
  }

  func testAFileOutsideTheFolderHasNoFolders() {
    XCTAssertEqual(PathWords(file: URL(fileURLWithPath: "/elsewhere/photo.jpg"), root: root).folders, [])
    XCTAssertEqual(PathWords(file: URL(fileURLWithPath: "/Users/someone/Desktop_privacy/clients_q80x/a.jpg"), root: root).folders, [],
                   "a folder whose name starts the same is not inside it")
  }

  // MARK: - Only what each kind of file can be asked

  func testAWordForAnotherKindIsPassedOverNotTheEnd() {
    let words = PathWords(folders: ["clips_privacy_mute"])
    XCTAssertEqual(words.read(for: .jpeg).tools, [], "a photograph is not muted")
    XCTAssertEqual(words.read(for: .jpeg).privacy, .stripAll, "and the word before mute is still read")
    XCTAssertEqual(words.read(for: .quickTimeMovie).tools, [.mute])
  }

  func testAFolderAsksEachKindOnlyWhatItCanDo() {
    let words = PathWords(folders: ["delivery_10MB_privacy"])
    XCTAssertEqual(words.read(for: .jpeg).ceiling, 10_000_000)
    XCTAssertNil(words.read(for: .quickTimeMovie).ceiling, "only pictures are measured and written again")
    XCTAssertEqual(words.read(for: .quickTimeMovie).privacy, .stripAll)
    XCTAssertTrue(words.read(for: .json).isEmpty)
    XCTAssertTrue(words.read(for: nil).isEmpty)
  }

  func testAFolderThatAsksDoesNotAskForEveryFile() {
    XCTAssertNil(PathWords(folders: ["photos_asksize"]).read(for: .jpeg).ask)
  }

  // MARK: - Presets named by folders

  func testTheNearestFoldersPresetThatTakesTheFileRuns() {
    let web = preset("Web", word: "web")
    var email = preset("Email", word: "email")
    let photo = URL(fileURLWithPath: "/x/clients_web/rossi_email/photo.jpg")
    let words = PathWords(folders: ["clients_web", "rossi_email"])
    XCTAssertEqual(words.preset(for: photo, in: [web, email])?.name, "Email")

    email.category = .video
    XCTAssertEqual(words.preset(for: photo, in: [web, email])?.name, "Web", "a preset that does not take the file gives way to the next one out")
  }

  func testAPresetsWordInAFolderDoesNotEndTheRun() {
    XCTAssertEqual(PathWords(folders: ["delivery_privacy_web"]).read(for: .jpeg, presets: [preset("Web", word: "web")]).privacy, .stripAll)
  }

  func testAWatchedFoldersOwnNameCounts() {
    let file = URL(fileURLWithPath: "/w/photos_privacy/new.jpg")
    guard case .run(let preset) = Arrival.of(file, folderPreset: nil, presets: [], onlyWhenRenamed: false, in: PathWords(folders: ["photos_privacy"])) else {
      return XCTFail("the folder's word is an instruction")
    }
    XCTAssertEqual(preset.inherited.privacy, .stripAll)
  }

  func testWithoutFoldersAnArrivalIsAsItWas() {
    let file = URL(fileURLWithPath: "/w/new.jpg")
    XCTAssertEqual(Arrival.of(file, folderPreset: nil, presets: [], onlyWhenRenamed: false), .leave)
    XCTAssertEqual(Arrival.of(file, folderPreset: nil, presets: [], onlyWhenRenamed: false, in: PathWords(folders: ["photos"])), .leave)
  }

  // MARK: - Folder names once the words are out

  func testAFoldersNameLosesItsWords() {
    XCTAssertEqual(PathWords.plain("rossi_800px"), "rossi")
    XCTAssertEqual(PathWords.plain("delivery_10MB_privacy"), "delivery")
    XCTAssertEqual(PathWords.plain("clients_web", presets: [preset("Web", word: "web")]), "clients")
    XCTAssertEqual(PathWords.plain("clips_mute"), "clips")
    XCTAssertEqual(PathWords.plain("2024_report"), "2024_report", "a word in the middle of a name is the name")
    XCTAssertEqual(PathWords.plain("privacy"), "privacy", "the first piece is always the name")
  }

  func testWordsAreWrittenAsTheyAreTyped() {
    XCTAssertEqual(Read(ceiling: 10_000_000, privacy: .stripAll, width: 800, quality: 80, tools: [.mute]).words,
                   ["_max10MB", "_800px", "_q80", "_privacy", "_mute"])
    XCTAssertEqual(SizeInName.word(for: 1_500_000_000), "max1.5GB")
  }

  // MARK: - `_max500kb`

  /// `_max500kb` is `_500KB` said the way people say it: the same ceiling,
  /// however the unit is cased.
  func test_maxBeforeASize_isTheSameSize() {
    let written: [(String, Int)] = [
      ("max500kb", 500_000), ("max500KB", 500_000), ("MAX500Kb", 500_000), ("max2mb", 2_000_000),
      ("max2MB", 2_000_000), ("max1.5GB", 1_500_000_000), ("max1,5mb", 1_500_000),
    ]
    for (word, bytes) in written {
      XCTAssertEqual(SizeInName.bytes(in: word), bytes, word)
      XCTAssertEqual(NameTokens.read("holiday_\(word).jpg").ceiling, bytes, word)
    }
    XCTAssertEqual(NameTokens.read("holiday_max500kb.jpg"), NameTokens.read("holiday_500KB.jpg"))
    XCTAssertEqual(NameTokens.read("holiday_max2mb_privacy.jpg"), NameTokens.read("holiday_2MB_privacy.jpg"))
    XCTAssertEqual(NameTokens.read("shot_1x_max500kb.png"), NameTokens.read("shot_1x_500KB.png"))
    XCTAssertEqual(PathWords.plain("delivery_max10MB_privacy"), "delivery")
  }

  /// The old spelling is read as it always was.
  func test_aSizeWithoutMax_isStillRead() {
    XCTAssertEqual(SizeInName.bytes(in: "500KB"), 500_000)
    XCTAssertEqual(SizeInName.bytes(in: "2mb"), 2_000_000)
    XCTAssertEqual(NameTokens.read("holiday_2024_5MB.jpg").ceiling, 5_000_000)
  }

  func test_maxWithoutASize_isNoWord() {
    for word in ["max", "max500", "maxkb", "maximum2mb", "max4k", "max0mb", "maxmax2mb", "2mbmax"] {
      XCTAssertNil(SizeInName.bytes(in: word), word)
    }
    XCTAssertNil(NameTokens.read("wallpaper_max.png").ceiling)
  }

  /// Said back, a ceiling is written the way it is now shown.
  func test_aSizeIsWrittenWithMax() {
    XCTAssertEqual(SizeInName.word(for: 500_000), "max500KB")
    XCTAssertEqual(SizeInName.word(for: 2_000_000), "max2MB")
    XCTAssertEqual(SizeInName.bytes(in: SizeInName.word(for: 1_500_000_000)), 1_500_000_000)
  }
}
