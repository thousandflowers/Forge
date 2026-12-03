import XCTest
@testable import Forge

/// What a name did, and what it passed over, word by word.
final class NameReportTests: XCTestCase {
  private func report(_ name: String, before: String? = nil, presets: [RulePreset] = []) -> NameReport {
    NameReport(name, before: before, presets: presets)
  }

  private func lines(_ name: String, before: String? = nil) -> [String] { report(name, before: before).notes.map(\.line) }

  // MARK: - What is said about a word

  func test_aWordThatWasDoneIsSaidAsItWasWritten() {
    XCTAssertEqual(lines("holiday_800px_privacy.jpg"), ["_800px", "_privacy"])
  }

  func test_aWordForAnotherKindOfFileSaysWhichKind() {
    XCTAssertEqual(lines("holiday.jpg", before: nil), [])
    XCTAssertEqual(lines("holiday_1080p.jpg", before: "holiday.jpg"), ["_1080p skipped: only for videos"])
    XCTAssertEqual(lines("talk_gray.m4a", before: "talk.m4a"), ["_gray skipped: only for images and videos"])
    XCTAssertEqual(lines("talk_800px.m4a", before: "talk.m4a"), ["_800px skipped: only for images, videos and documents"])
  }

  func test_aWordNobodyKnowsSaysSo() {
    XCTAssertEqual(lines("holiday_foo.jpg", before: "holiday.jpg"), ["_foo skipped: not a word Forge knows"])
  }

  // MARK: - Which pieces are words at all

  /// A file that comes called `holidays_sea.jpg` is a photograph of the sea.
  func test_aNameThatCameAsItIsIsOnlyAName() {
    XCTAssertEqual(lines("holidays_sea.jpg"), [])
    XCTAssertEqual(lines("my_reverse_notes.mp4"), [], "read as it always was: an instruction comes at the end")
    XCTAssertTrue(report("holidays_sea.jpg").read.isEmpty)
  }

  /// Everything typed in a rename is taken for a word, and the ones that are
  /// words are done whatever stands among them.
  func test_whatWasJustTypedIsAllRead() {
    let said = report("holiday_800px_foo_1080p.jpg", before: "holiday.jpg")
    XCTAssertEqual(said.notes.map(\.line), ["_800px", "_foo skipped: not a word Forge knows", "_1080p skipped: only for videos"])
    XCTAssertEqual(said.read.width, 800)
    XCTAssertEqual(said.typed, 3)
  }

  /// What was there before the rename is read as it always was.
  func test_whatWasThereBeforeIsReadAsBefore() {
    let said = report("holiday_800px_privacy.jpg", before: "holiday_800px.jpg")
    XCTAssertEqual(said.notes.map(\.line), ["_800px", "_privacy"])
    XCTAssertEqual(said.typed, 1)
    XCTAssertEqual(report("trip_to_rome_q80.jpg", before: "trip_to_rome.jpg").notes.map(\.line), ["_q80"])
  }

  /// A file given another name altogether was named, and not told anything:
  /// a download that sheds its temporary name, a photograph called after
  /// where it was taken. Read as one that came, and nothing is said.
  func test_aFileGivenAnotherNameWasNamed_notTold() {
    let download = report("my_report_final.pdf", before: "Unconfirmed 123.crdownload")
    XCTAssertEqual(download.typed, 0)
    XCTAssertFalse(download.saysNothing)
    XCTAssertEqual(download.notes, [])
    XCTAssertEqual(report("Vacation_Rome.jpg", before: "IMG_1234.jpg").typed, 0)
    XCTAssertEqual(report("sea_gary.jpg", before: "IMG.jpg").close, [:], "and Gary is not asked about")
    XCTAssertEqual(lines("sea_800px.jpg", before: "IMG_1234.jpg"), ["_800px"], "a word at the end is one, as it always was")
    XCTAssertEqual(lines("report_10MB_note.pdf", before: "x.download"), [])
  }

  func test_theFirstPieceIsNeverAWord() {
    XCTAssertEqual(lines("800px.jpg", before: "holiday.jpg"), [])
    XCTAssertEqual(lines("800px_privacy.jpg", before: "holiday.jpg"), ["_privacy"])
  }

  /// A change of case, or of extension, typed nothing.
  func test_aRenameThatAddsNoPieceTypedNothing() {
    XCTAssertEqual(report("Holiday_800px.jpg", before: "holiday_800px.jpg").typed, 0)
    XCTAssertEqual(report("holiday_800px.png", before: "holiday_800px.jpg").typed, 0)
  }

  func test_aPresetsOwnWordIsAWord() {
    var web = RulePreset(name: "Web", description: "", category: .custom)
    web.nameTrigger = "web"
    let said = report("photo_web_foo.jpg", before: "photo.jpg", presets: [web])
    XCTAssertEqual(said.notes.map(\.line), ["_web", "_foo skipped: not a word Forge knows"])
    XCTAssertFalse(said.saysNothing)
  }

  func test_aWordThatAsksIsAWord() {
    XCTAssertEqual(lines("photo_ask.jpg", before: "photo.jpg"), ["_ask"])
  }

  // MARK: - Whether anything is to be done

  func test_nothingTypedIsUnderstood_nothingIsToBeDone() {
    XCTAssertTrue(report("holiday_foo.jpg", before: "holiday.jpg").saysNothing)
    XCTAssertTrue(report("holiday_1080p.jpg", before: "holiday.jpg").saysNothing)
    XCTAssertFalse(report("holiday_800px_foo.jpg", before: "holiday.jpg").saysNothing)
    XCTAssertFalse(report("holiday.jpg", before: "holidays.jpg").saysNothing, "nothing was typed for Forge")
    XCTAssertFalse(report("holiday_foo.jpg").saysNothing, "it came called that")
  }

  // MARK: - A slip of the finger

  func test_aSlipIsOfferedTheWordItWasMeantToBe() {
    XCTAssertEqual(report("photo_privcy.jpg", before: "photo.jpg").close, ["privcy": ["privacy"]])
    XCTAssertEqual(report("photo_gary.jpg", before: "photo.jpg").close, ["gary": ["gray"]])
    XCTAssertEqual(report("photo_800xp.jpg", before: "photo.jpg").close, ["800xp": ["800px"]])
    XCTAssertEqual(report("photo_foo.jpg", before: "photo.jpg").close, [:])
  }

  /// Only a word this file could take: `_trip` on a photograph is a trip.
  func test_aSlipIsOnlyOfferedWhatThisFileTakes() {
    XCTAssertEqual(report("rome_mite.jpg", before: "rome.jpg").close, [:], "mute is for videos")
    XCTAssertEqual(report("rome_mite.mov", before: "rome.mov").close, ["mite": ["mute"]])
  }

  /// A number is a date or a count, and one letter beside a number is a
  /// version: neither is a word with a slip in it.
  func test_numbersAndVersionsAreNotSlips() {
    XCTAssertEqual(report("clip_2024.mov", before: "clip.mov").close, [:])
    XCTAssertEqual(report("report_v20.pdf", before: "report.pdf").close, [:])
  }

  func test_aPresetsOwnWordCanBeMeantToo() {
    var web = RulePreset(name: "Web", description: "", category: .custom)
    web.nameTrigger = "website"
    XCTAssertEqual(report("photo_websit.jpg", before: "photo.jpg", presets: [web]).close, ["websit": ["website"]])
  }

  /// Taken as meant without asking only where no name looks like it by
  /// chance: one word it could be, six letters at least, no number in it.
  func test_onlyALongWordWithOneMeaningIsCorrectedWithoutAsking() {
    XCTAssertEqual(report("photo_privcy.jpg", before: "photo.jpg").corrected, "photo_privacy.jpg")
    XCTAssertNil(report("photo_gary.jpg", before: "photo.jpg").corrected, "four letters: Gary is a name")
    XCTAssertNil(report("photo_800xp.jpg", before: "photo.jpg").corrected, "a number is asked about")
    XCTAssertNil(report("photo_foo.jpg", before: "photo.jpg").corrected)
    XCTAssertNil(report("photo_privacy.jpg", before: "photo.jpg").corrected)
  }

  func test_theNameWithAWordPutRight() {
    let said = report("photo_800px_gary.JPG", before: "photo.JPG")
    XCTAssertEqual(said.name(putting: "gray", for: "gary"), "photo_800px_gray.JPG")
    // Only the word: whatever else the name is made of is somebody's.
    XCTAssertEqual(report("a__b_gary.jpg", before: "a__b.jpg").name(putting: "gray", for: "gary"), "a__b_gray.jpg")
    XCTAssertEqual(report("photo_gary_.jpg", before: "photo.jpg").name(putting: "gray", for: "gary"), "photo_gray_.jpg")
    XCTAssertEqual(report("gary_gary.jpg", before: "gary.jpg").name(putting: "gray", for: "gary"), "gary_gray.jpg")
    XCTAssertEqual(report("photo_garys_gary.jpg", before: "photo.jpg").name(putting: "gray", for: "gary"), "photo_garys_gray.jpg")
  }

  /// Beside the word on the card: why, without saying the word again.
  func test_whatBecameOfAWord_withoutTheWord() {
    let said = report("holiday_800px_foo_1080p.jpg", before: "holiday.jpg")
    XCTAssertEqual(said.notes.map(\.reason), [nil, "not a word Forge knows", "only for videos"])
    XCTAssertEqual(WordNote(word: "privcy", verdict: .readAs("privacy")).reason, "read as _privacy")
    XCTAssertEqual(WordNote(word: "web", verdict: .notForThis([])).reason, "not for this kind of file")
  }

  /// A word put right says what it was read as.
  func test_aWordReadAsAnotherSaysSo() {
    XCTAssertEqual(WordNote(word: "privcy", verdict: .readAs("privacy")).line, "_privcy read as _privacy")
  }

  func test_itIsKeptInHistory() throws {
    let notes = report("holiday_800px_foo_1080p.jpg", before: "holiday.jpg").notes + [WordNote(word: "privcy", verdict: .readAs("privacy"))]
    XCTAssertEqual(try JSONDecoder().decode([WordNote].self, from: JSONEncoder().encode(notes)), notes)
  }
}

/// What is done about a file that has just been given words.
final class ArrivalSaidTests: XCTestCase {
  private let folder = URL(fileURLWithPath: "/watched")

  private func arrival(_ name: String, before: String, folderPreset: RulePreset? = nil, presets: [RulePreset] = [], onlyWhenRenamed: Bool = true) -> Arrival {
    Arrival.of(
      folder.appendingPathComponent(name), folderPreset: folderPreset, presets: presets, onlyWhenRenamed: onlyWhenRenamed,
      renamed: true, said: NameReport(name, before: before, presets: presets)
    )
  }

  private var everything: RulePreset { RulePreset(name: "Web JPEG", description: "", category: .custom, actions: [.quality(level: 70)]) }

  /// The words that are words are done, whatever was typed among them.
  func test_theWordsAmongWhatWasTypedAreDone() throws {
    guard case .run(let preset) = arrival("holiday_800px_foo.jpg", before: "holiday.jpg") else { return XCTFail("it was asked for by name") }
    XCTAssertEqual(preset.inherited.width, 800)
    XCTAssertEqual(preset.said?.notes.map(\.line), ["_800px", "_foo skipped: not a word Forge knows"])
  }

  func test_aToolAmongWhatWasTypedIsDoneToo() throws {
    guard case .run(let preset) = arrival("clip_foo_mute.mov", before: "clip.mov") else { return XCTFail("it was asked for by name") }
    XCTAssertEqual(preset.inherited.tools, [.mute])
  }

  /// Nothing typed is understood: nothing is done, and it is said why. Even
  /// where the folder would have converted it anyway.
  func test_nothingUnderstood_nothingIsDone_evenWhereTheFolderHasAPreset() {
    for (preset, only) in [(nil, true), (everything, false)] as [(RulePreset?, Bool)] {
      guard case .notUnderstood(let said) = arrival("holiday_foo.jpg", before: "holiday.jpg", folderPreset: preset, onlyWhenRenamed: only) else {
        return XCTFail("it says nothing Forge knows")
      }
      XCTAssertEqual(said.notes.map(\.line), ["_foo skipped: not a word Forge knows"])
    }
    guard case .notUnderstood = arrival("holiday_1080p.jpg", before: "holiday.jpg") else { return XCTFail("it is for videos") }
  }

  /// A slip is asked about before anything is done, with whatever else was said.
  func test_aSlipIsAskedAboutFirst() {
    guard case .meant(let said) = arrival("holiday_800px_gary.jpg", before: "holiday.jpg") else { return XCTFail("gray is one slip away") }
    XCTAssertEqual(said.close, ["gary": ["gray"]])
  }

  /// Left as it was written, what else was said is done.
  func test_aSlipLeftAsItIs_theRestIsDone() {
    let name = "holiday_800px_gary.jpg", said = NameReport(name, before: "holiday.jpg").leavingSlips
    guard case .run(let preset) = Arrival.of(folder.appendingPathComponent(name), folderPreset: nil, presets: [], onlyWhenRenamed: true, said: said) else {
      return XCTFail("800px is a word")
    }
    XCTAssertEqual(preset.inherited.width, 800)
  }

  /// A preset that asks is told what was typed too, for its card and History.
  func test_whatWasTypedGoesWithAQuestionToo() {
    guard case .ask(let request) = arrival("photo_foo_ask.jpg", before: "photo.jpg") else { return XCTFail("it asks") }
    XCTAssertEqual(request.preset.said?.notes.map(\.line), ["_foo skipped: not a word Forge knows", "_ask"])
  }

  /// A number typed after the name is a date or a count: nothing is said.
  func test_aNumberTypedIsPartOfTheName() {
    XCTAssertEqual(arrival("beach_01.jpg", before: "beach.jpg"), .leave)
    XCTAssertEqual(NameReport("beach_2024_800px.jpg", before: "beach.jpg").notes.map(\.line), ["_800px"])
  }

  /// A rename that typed nothing for Forge is what it always was.
  func test_aRenameWithoutWordsIsAsBefore() {
    XCTAssertEqual(arrival("holidays.jpg", before: "holiday.jpg"), .leave)
    guard case .run(let preset) = arrival("holidays.jpg", before: "holiday.jpg", folderPreset: everything, onlyWhenRenamed: false) else {
      return XCTFail("the folder converts what arrives")
    }
    XCTAssertEqual(preset.name, "Web JPEG")
  }

  /// A word put right is said as what it was read as.
  func test_aWordPutRightIsSaidSo() {
    let said = NameReport("photo_privacy.jpg", before: "photo.jpg").reading("privcy", as: "privacy")
    XCTAssertEqual(said.notes.map(\.line), ["_privcy read as _privacy"])
    XCTAssertEqual(said.read.privacy, .stripAll)
  }
}
