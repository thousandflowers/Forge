import ArgumentParser
import XCTest
@testable import Forge

/// Which subfolders of a watched folder are watched with it: none, the ones
/// whose names say what they want, or all of them.
final class SubfolderModeTests: BaseTestCase {
  private typealias Mode = MonitoredFolder.Subfolders

  private func watched(_ mode: Mode, at url: URL = URL(fileURLWithPath: "/tmp/watched")) -> MonitoredFolder {
    MonitoredFolder(url: url, ruleId: UUID(), destinationMode: .copyTo, subfolders: mode)
  }

  private let says: @Sendable (String) -> Bool = { Arrival.says(folderNamed: $0, presets: []) }

  // MARK: - The three of them

  func test_thereAreThree_inTheOrderTheyAreOffered() {
    XCTAssertEqual(Mode.allCases, [.none, .named, .all])
    XCTAssertEqual(Mode.allCases.map(\.title), ["None", "Named only", "All"])
  }

  func test_eachSaysWhatItWatches() {
    XCTAssertEqual(Mode.none.explanation, "Only what lands in the folder itself.")
    XCTAssertEqual(Mode.named.explanation, "Also what lands in a subfolder whose name says what it wants, like Trip_800px.")
    XCTAssertEqual(Mode.all.explanation, "Also what lands in any subfolder.")
  }

  func test_aFolderWatchesNoSubfolders_untilSomebodySaysSo() {
    XCTAssertEqual(MonitoredFolder(url: URL(fileURLWithPath: "/tmp/in"), ruleId: UUID(), destinationMode: .copyTo).subfolders, .none)
  }

  func test_theDetailSaysWhich() {
    var folder = watched(.none)
    folder.destinationMode = .overwrite
    XCTAssertEqual(folder.detail(presetName: "Web"), "Web · replaces the originals · subfolders ignored")
    folder.subfolders = .named
    XCTAssertEqual(folder.detail(presetName: "Web"), "Web · replaces the originals · named subfolders too")
    folder.subfolders = .all
    XCTAssertEqual(folder.detail(presetName: "Web"), "Web · replaces the originals · subfolders too")
  }

  // MARK: - What each one covers

  func test_none_isTheFolderItselfAndNothingBelow() {
    let folder = watched(.none)
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/a.png"), says: says))
    XCTAssertFalse(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip_800px/a.png"), says: says))
    XCTAssertFalse(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip/a.png"), says: says))
  }

  func test_all_isEverythingBelow() {
    let folder = watched(.all)
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/a.png"), says: says))
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip/deeper/a.png"), says: says))
  }

  func test_named_isTheFolder_andTheSubfoldersWhoseNamesSaySomething() {
    let folder = watched(.named)
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/a.png"), says: says))
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip_800px/a.png"), says: says))
    XCTAssertTrue(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip_800px/day one/a.png"), says: says), "and whatever is in one of them")
    XCTAssertFalse(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip/a.png"), says: says), "a name that says nothing")
    XCTAssertFalse(folder.covers(URL(fileURLWithPath: "/tmp/watched/Trip/web_800px/a.png"), says: says), "it is the folder inside the watched one that has to say it")
    XCTAssertFalse(folder.covers(URL(fileURLWithPath: "/tmp/watched/.hidden_800px/a.png"), says: says))
  }

  func test_aSubfolderItself_isHeardWhereAFileInItsPlaceWouldBe() {
    XCTAssertTrue(watched(.none).covers(URL(fileURLWithPath: "/tmp/watched/Trip_800px", isDirectory: true), says: says), "a folder given words there, as before")
    XCTAssertFalse(watched(.named).covers(URL(fileURLWithPath: "/tmp/watched/Trip/inside", isDirectory: true), says: says))
    XCTAssertTrue(watched(.named).covers(URL(fileURLWithPath: "/tmp/watched/Trip_800px/inside", isDirectory: true), says: says))
  }

  func test_nothingOutsideIsCovered_whateverItIsCalled() {
    for mode in Mode.allCases {
      XCTAssertFalse(watched(mode).covers(URL(fileURLWithPath: "/tmp/elsewhere/a.png"), says: says), "\(mode)")
      XCTAssertFalse(watched(mode).covers(URL(fileURLWithPath: "/tmp/watched_800px/a.png"), says: says), "\(mode): a neighbour whose name begins the same")
      XCTAssertFalse(watched(mode).covers(URL(fileURLWithPath: "/tmp/watched"), says: says), "\(mode): the folder is not in itself")
    }
  }

  /// Asked of the place, where there is no file to ask about yet.
  func test_aPlaceIsHeard_whereAFileInItWouldBe() {
    let named = URL(fileURLWithPath: "/tmp/watched/Trip_800px", isDirectory: true), plain = URL(fileURLWithPath: "/tmp/watched/Trip", isDirectory: true)
    XCTAssertTrue(watched(.none).hears(in: URL(fileURLWithPath: "/tmp/watched"), says: says))
    XCTAssertFalse(watched(.none).hears(in: named, says: says))
    XCTAssertTrue(watched(.named).hears(in: named, says: says))
    XCTAssertFalse(watched(.named).hears(in: plain, says: says))
    XCTAssertTrue(watched(.all).hears(in: plain, says: says))
    XCTAssertFalse(watched(.all).hears(in: URL(fileURLWithPath: "/tmp"), says: says))
  }

  /// A scratch folder is under /var and under /private/var at once, and a
  /// file that is not there yet was told apart from the folder it is to be in.
  func test_aFileThatIsNotThereYet_isStillInItsFolder() throws {
    let root = try folder("watched"), inside = try folder("watched/Trip_100px")
    let underPrivate = URL(fileURLWithPath: "/private" + inside.path).appendingPathComponent("not yet.png")
    try XCTSkipUnless(FileManager.default.fileExists(atPath: "/private" + inside.path), "the scratch folder is not under /private here")
    XCTAssertEqual(PathWords(file: underPrivate, root: root).folders, ["watched", "Trip_100px"])
    XCTAssertTrue(watched(.named, at: root).covers(underPrivate, says: says))
  }

  func test_aPresetsWordIsAWordInAFoldersNameToo() {
    var web = RulePreset(name: "Web", description: "", category: .image)
    web.nameTrigger = "web"
    let file = URL(fileURLWithPath: "/tmp/watched/clients_web/a.png")
    XCTAssertTrue(watched(.named).covers(file) { Arrival.says(folderNamed: $0, presets: [web]) })
    XCTAssertFalse(watched(.named).covers(file, says: says), "without the preset, web is a name")
  }

  // MARK: - Kept, and read from before

  private func decode(_ extra: String) throws -> MonitoredFolder {
    let json = #"{"id":"7144E204-662E-4E7A-A990-3DCEF7916560","url":"file:///tmp/in","ruleId":"7144E204-662E-4E7A-A990-3DCEF7916561","destinationMode":"copy_to","isActive":true,"onlyWhenRenamed":true"# + extra + "}"
    return try JSONDecoder().decode(MonitoredFolder.self, from: Data(json.utf8))
  }

  func test_aFolderSavedWithSubfoldersOn_watchesAllOfThem() throws {
    let folder = try decode(#","includeSubfolders":true"#)
    XCTAssertEqual(folder.subfolders, .all)
    XCTAssertTrue(folder.onlyWhenRenamed, "and the rest of it is as it was")
    XCTAssertEqual(folder.url.path, "/tmp/in")
  }

  func test_aFolderSavedWithSubfoldersOff_orBeforeThereWereAny_watchesNone() throws {
    XCTAssertEqual(try decode(#","includeSubfolders":false"#).subfolders, .none)
    XCTAssertEqual(try decode("").subfolders, .none)
  }

  func test_theChoiceIsKept() throws {
    for mode in Mode.allCases {
      let folder = watched(mode)
      let back = try JSONDecoder().decode(MonitoredFolder.self, from: JSONEncoder().encode(folder))
      XCTAssertEqual(back.subfolders, mode)
      XCTAssertEqual(back, folder, "and everything else with it")
    }
  }

  func test_whatIsChosenNow_winsOverWhatWasSavedBefore() throws {
    XCTAssertEqual(try decode(#","includeSubfolders":true,"subfolders":"named""#).subfolders, .named)
    XCTAssertEqual(try decode(#","includeSubfolders":false,"subfolders":"all""#).subfolders, .all)
  }

  /// Opened again by the version before this one, a folder goes on watching
  /// what that version can: all of its subfolders, or none.
  func test_anOlderForgeStillReadsIt() throws {
    func saved(_ mode: Mode) throws -> [String: Any] {
      try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(watched(mode))) as? [String: Any])
    }
    XCTAssertEqual(try saved(.all)["includeSubfolders"] as? Bool, true)
    XCTAssertEqual(try saved(.named)["includeSubfolders"] as? Bool, false, "it knows nothing of names: none is the safe half")
    XCTAssertEqual(try saved(.none)["includeSubfolders"] as? Bool, false)
    XCTAssertEqual(try saved(.named)["subfolders"] as? String, "named")
  }

  /// Written by a later version with a choice this one has not heard of: the
  /// folder is still there, watching what the older setting says.
  func test_aChoiceFromLater_doesNotLoseTheFolder() throws {
    XCTAssertEqual(try decode(#","includeSubfolders":true,"subfolders":"siblings""#).subfolders, .all)
    XCTAssertEqual(try decode(#","subfolders":"siblings""#).subfolders, .none)
  }

  // MARK: - What a name in a named subfolder is taken to say

  private func arrival(_ path: String, root: String = "/tmp/watched", onlyWhenRenamed: Bool = true, renamed: Bool = false) -> Arrival {
    let url = URL(fileURLWithPath: path)
    return Arrival.of(url, folderPreset: nil, presets: [], onlyWhenRenamed: onlyWhenRenamed, renamed: renamed,
                      in: PathWords(file: url, root: URL(fileURLWithPath: root)))
  }

  /// Where only renames count, a file that only arrives is left alone: a
  /// screenshot on the Desktop asks nothing. Put into `Trip_800px` it is where
  /// somebody made a place for it, and the folder's name is the asking.
  func test_whereOnlyRenamesCount_aFileThatLandsInANamedSubfolderIsDone() throws {
    guard case .run(let preset) = arrival("/tmp/watched/Trip_800px/photo.png") else { return XCTFail("left alone") }
    XCTAssertEqual(preset.name, Arrival.fromItsName)
    XCTAssertEqual(preset.inherited.width, 800)
  }

  func test_inASubfolderThatSaysNothing_itIsLeftAsBefore() {
    XCTAssertEqual(arrival("/tmp/watched/Trip/photo.png"), .leave)
    XCTAssertEqual(arrival("/tmp/watched/photo.png"), .leave)
  }

  /// The watched folder's own name was never the asking, where only renames
  /// count: it is the Desktop, whatever it is called.
  func test_theWatchedFoldersOwnName_doesNotMakeEveryArrivalARequest() {
    XCTAssertEqual(arrival("/tmp/inbox_800px/photo.png", root: "/tmp/inbox_800px"), .leave)
  }

  func test_aWordForAnotherKindOfFile_asksNothingOfThisOne() {
    XCTAssertEqual(arrival("/tmp/watched/clips_mute/photo.png"), .leave, "a folder that mutes has nothing to say to a picture")
  }

  /// A preset's own word in the subfolder's name is asking too: `Trip_web`
  /// does to what lands in it what Web does.
  func test_aSubfolderCalledByAPresetsWord_doesThatPreset() {
    var web = RulePreset(name: "Web", description: "", category: .image)
    web.nameTrigger = "web"
    let url = URL(fileURLWithPath: "/tmp/watched/Trip_web/photo.png")
    let found = Arrival.of(url, folderPreset: nil, presets: [web], onlyWhenRenamed: true, renamed: false,
                           in: PathWords(file: url, root: URL(fileURLWithPath: "/tmp/watched")))
    XCTAssertEqual(found, .run(web))
  }

  /// What the watched folder is called does not become asking because a
  /// subfolder says something to another kind of file.
  func test_theWatchedFoldersOwnName_isNotLentToASubfolderThatAsksNothingOfTheFile() {
    XCTAssertEqual(arrival("/tmp/inbox_800px/clips_mute/photo.png", root: "/tmp/inbox_800px"), .leave)
  }

  // MARK: - Told apart from a rename

  /// A file renamed in a named subfolder is a file renamed, not one that came:
  /// what is in those subfolders is known by name when watching begins.
  func test_whatIsInANamedSubfolder_isKnownByName_whenWatchingBegins() throws {
    let root = try folder("watched")
    let inNamed = try Fixture.image(at: try folder("watched/Trip_100px").appendingPathComponent("a.png"), width: 8, height: 8)
    let inPlain = try Fixture.image(at: try folder("watched/Trip").appendingPathComponent("b.png"), width: 8, height: 8)
    let memory = RenameMemory()
    memory.remember(watched(.named, at: root), says: says)

    let renamed = inNamed.deletingLastPathComponent().appendingPathComponent("a_gray.png")
    try FileManager.default.moveItem(at: inNamed, to: renamed)
    XCTAssertEqual(memory.nameBefore(renamed), "a.png")
    XCTAssertNil(memory.nameBefore(inPlain), "nobody was watching that one")
  }

  func test_withNoSubfoldersWatched_onlyTheFolderItselfIsLearnt_andWithAllEverything() throws {
    let root = try folder("watched")
    let deep = try Fixture.image(at: try folder("watched/Trip/deeper").appendingPathComponent("a.png"), width: 8, height: 8)
    let moved = deep.deletingLastPathComponent().appendingPathComponent("b.png")

    let none = RenameMemory()
    none.remember(watched(.none, at: root), says: says)
    let all = RenameMemory()
    all.remember(watched(.all, at: root), says: says)
    try FileManager.default.moveItem(at: deep, to: moved)

    XCTAssertNil(none.nameBefore(moved))
    XCTAssertEqual(all.nameBefore(moved), "a.png")
  }

  // MARK: - The command line

  private func watch(_ arguments: String...) throws -> ForgeCommand.Watch {
    try ForgeCommand.Watch.parse(["/tmp/in", "--to", "png", "--out", "/tmp/out"] + arguments)
  }

  func test_theCommandLineSaysWhich() throws {
    XCTAssertEqual(try watch().subfolderMode, .none)
    XCTAssertEqual(try watch("--subfolders", "named").subfolderMode, .named)
    XCTAssertEqual(try watch("--subfolders", "all").subfolderMode, .all)
    XCTAssertEqual(try watch("--subfolders", "none").subfolderMode, .none)
  }

  func test_recursive_stillMeansAllOfThem() throws {
    XCTAssertEqual(try watch("--recursive").subfolderMode, .all)
    XCTAssertEqual(try watch("--recursive", "--subfolders", "all").subfolderMode, .all)
  }

  func test_sayingBothAndNotTheSame_isRefused_andSoIsAWordThatIsNotOne() {
    XCTAssertThrowsError(try watch("--recursive", "--subfolders", "named")) { error in
      XCTAssertTrue(ForgeCommand.Watch.message(for: error).contains("--recursive"), ForgeCommand.Watch.message(for: error))
    }
    XCTAssertThrowsError(try watch("--subfolders", "some"))
  }
}

/// A folder made a moment ago is still arriving, as far as macOS tells it:
/// its creation is delivered just after watching begins, and one whose name
/// says something is then waited for whole. These were there before.
private func longThere() async throws { try await Task.sleep(nanoseconds: 1_500_000_000) }

/// When a file in a watched folder is converted: whatever arrives, only what
/// is renamed, or that and whatever is put into a subfolder with a name.
final class WhenAFileIsConvertedTests: BaseTestCase {
  private typealias Converts = MonitoredFolder.Converts

  private func watched(_ converts: Converts, _ subfolders: MonitoredFolder.Subfolders = .named) -> MonitoredFolder {
    var folder = MonitoredFolder(url: URL(fileURLWithPath: "/tmp/watched"), ruleId: UUID(), destinationMode: .copyTo, subfolders: subfolders)
    folder.converts = converts
    return folder
  }

  /// Every way the two ticks can stand: neither, both, one, the other.
  private let every: [Converts] = [.everything, .renamedOrPlaced, .renamed, .placed]

  /// Two things can ask, each ticked by itself; with neither ticked there is
  /// nothing to wait for, and whatever arrives is converted.
  func test_thereAreTwoTicks_andNeitherIsEverything() {
    XCTAssertEqual(Converts.choices, [.renamed, .placed])
    XCTAssertEqual(Converts.choices.map(\.title), ["Renamed files", "Files put in a named subfolder"])
    XCTAssertEqual(Converts.everything.title, "Everything")
    XCTAssertTrue(Converts.everything.isEmpty)
    XCTAssertEqual(Converts.renamedOrPlaced, [.renamed, .placed])
  }

  func test_eachSaysWhatItComesTo() {
    XCTAssertEqual(Converts.everything.explanation, "Whatever lands in the folder is converted.")
    XCTAssertEqual(Converts.renamedOrPlaced.explanation, "A file is left alone until its name says what it wants: photo_max2MB, photo_privacy, or a preset’s own word. One put into a subfolder like Trip_800px is converted as it lands, unless the subfolder says _once.")
    XCTAssertEqual(Converts.renamed.explanation, "A file is left alone until its name says what it wants, in a subfolder like Trip_800px too, unless the subfolder says _always.")
    XCTAssertEqual(Converts.placed.explanation, "A file put into a subfolder like Trip_800px is converted as it lands, unless the subfolder says _once. Anywhere else it is left alone, whatever it is called.")
  }

  /// A tick is put on or taken off; the last one taken off leaves Everything,
  /// and Everything taken off leaves both.
  func test_ticking() {
    XCTAssertEqual(Converts.everything.toggled(.renamed), .renamed)
    XCTAssertEqual(Converts.renamed.toggled(.placed), .renamedOrPlaced)
    XCTAssertEqual(Converts.renamedOrPlaced.toggled(.renamed), .placed)
    XCTAssertEqual(Converts.placed.toggled(.placed), .everything)
    XCTAssertEqual(Converts.renamed.settingEverything(true), .everything)
    XCTAssertEqual(Converts.everything.settingEverything(false), .renamedOrPlaced)
    XCTAssertEqual(Converts.renamed.settingEverything(false), .renamed, "it was not everything: nothing to take off")
  }

  func test_aFolderConvertsWhateverArrives_untilSomebodySaysOtherwise() {
    XCTAssertEqual(MonitoredFolder(url: URL(fileURLWithPath: "/tmp/in"), ruleId: UUID(), destinationMode: .copyTo).converts, .everything)
  }

  /// It is what a folder is asked in three parts, said as one.
  func test_theChoiceIsWhatTheFolderIsAsked() {
    XCTAssertEqual(every.map { watched($0).converts }, every)
    XCTAssertEqual(every.map { watched($0).onlyWhenRenamed }, [false, true, true, true])
    XCTAssertEqual(every.dropFirst().map { watched($0).namesAsk }, [true, true, false])
    XCTAssertEqual(every.dropFirst().map { watched($0).namedSubfoldersAsk }, [true, false, true])
  }

  // MARK: - Kept, and read from before

  private func decode(_ extra: String) throws -> MonitoredFolder {
    let json = #"{"id":"7144E204-662E-4E7A-A990-3DCEF7916560","url":"file:///tmp/in","ruleId":"7144E204-662E-4E7A-A990-3DCEF7916561","destinationMode":"copy_to","isActive":true"# + extra + "}"
    return try JSONDecoder().decode(MonitoredFolder.self, from: Data(json.utf8))
  }

  func test_theChoiceIsKept() throws {
    for converts in every {
      let folder = watched(converts)
      let back = try JSONDecoder().decode(MonitoredFolder.self, from: JSONEncoder().encode(folder))
      XCTAssertEqual(back.converts, converts)
      XCTAssertEqual(back, folder)
    }
  }

  /// Saved before there was the choice, a folder goes on doing what it did.
  /// With all its subfolders watched and only renames counting, a file put
  /// into `Trip_800px` was left alone: it still is.
  func test_aFolderThatWatchedAllItsSubfoldersForRenames_stillWantsARename() throws {
    XCTAssertEqual(try decode(#","onlyWhenRenamed":true,"includeSubfolders":true"#).converts, .renamed)
  }

  /// With no subfolder watched there was nothing to be put into: the Desktop
  /// and Downloads are ready for the day their named subfolders are heard.
  func test_aFolderThatWatchedNoSubfolders_isReadyForNamedOnes() throws {
    XCTAssertEqual(try decode(#","onlyWhenRenamed":true,"includeSubfolders":false"#).converts, .renamedOrPlaced)
    XCTAssertEqual(try decode(#","onlyWhenRenamed":true"#).converts, .renamedOrPlaced)
    XCTAssertEqual(try decode("").converts, .everything)
    XCTAssertEqual(try decode(#","includeSubfolders":true"#).converts, .everything)
  }

  func test_whatIsChosenNow_winsOverWhatWasSavedBefore() throws {
    XCTAssertEqual(try decode(#","onlyWhenRenamed":true,"includeSubfolders":true,"namedSubfoldersAsk":true"#).converts, .renamedOrPlaced)
    XCTAssertEqual(try decode(#","onlyWhenRenamed":true,"namedSubfoldersAsk":false"#).converts, .renamed)
    XCTAssertEqual(try decode(#","subfolders":"named","onlyWhenRenamed":true,"namedSubfoldersAsk":true,"namesAsk":false"#).converts, .placed)
  }

  /// The version before this one reads the yes or no it always read.
  func test_anOlderForgeStillReadsIt() throws {
    let saved = try every.map { try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(watched($0))) as? [String: Any])["onlyWhenRenamed"] as? Bool }
    XCTAssertEqual(saved, [false, true, true, true])
  }

  // MARK: - What it comes to for a file

  private func arrival(_ path: String, _ converts: Converts, renamed: Bool = false) -> Arrival {
    let url = URL(fileURLWithPath: path), folder = watched(converts)
    return Arrival.of(url, folderPreset: nil, presets: [], onlyWhenRenamed: folder.onlyWhenRenamed, renamed: renamed,
                      namesAsk: folder.namesAsk, namedSubfoldersAsk: folder.namedSubfoldersAsk, in: PathWords(file: url, root: folder.url))
  }

  func test_renamedFilesOnly_aFilePutInANamedSubfolderIsLeftAlone() {
    XCTAssertEqual(arrival("/tmp/watched/Trip_800px/photo.png", .renamed), .leave)
  }

  /// Renamed there, it is done what its name says and what the folder's does.
  func test_renamedFilesOnly_oneRenamedInANamedSubfolderIsDoneBoth() throws {
    guard case .run(let preset) = arrival("/tmp/watched/Trip_800px/photo_privacy.png", .renamed, renamed: true) else { return XCTFail("left alone") }
    XCTAssertEqual(preset.inherited.width, 800)
  }

  func test_renamedOrPlaced_aFilePutInANamedSubfolderIsDone() throws {
    guard case .run(let preset) = arrival("/tmp/watched/Trip_800px/photo.png", .renamedOrPlaced) else { return XCTFail("left alone") }
    XCTAssertEqual(preset.inherited.width, 800)
  }

  // MARK: - Only what is put in a named subfolder

  /// With Renamed files not ticked a name asks nothing, wherever the file
  /// is but in a named subfolder: not its words, not a question, not a
  /// preset's own word, and a slip in it is not answered.
  func test_placedOnly_aNameAsksNothing() {
    XCTAssertEqual(arrival("/tmp/watched/photo_800px.png", .placed, renamed: true), .leave)
    XCTAssertEqual(arrival("/tmp/watched/Trip/photo_800px.png", .placed, renamed: true), .leave)
    XCTAssertEqual(arrival("/tmp/watched/photo_ask.png", .placed, renamed: true), .leave)

    var web = RulePreset(name: "Web", description: "", category: .image)
    web.nameTrigger = "web"
    let url = URL(fileURLWithPath: "/tmp/watched/photo_web.png"), folder = watched(.placed)
    let said = NameReport("photo_gary.png", before: "photo.png")
    for report in [nil, said] {
      let found = Arrival.of(url, folderPreset: nil, presets: [web], onlyWhenRenamed: true, renamed: true, said: report,
                             namesAsk: folder.namesAsk, namedSubfoldersAsk: folder.namedSubfoldersAsk, in: PathWords(file: url, root: folder.url))
      XCTAssertEqual(found, .leave)
    }
  }

  func test_placedOnly_whatIsPutInANamedSubfolderIsDone() throws {
    guard case .run(let preset) = arrival("/tmp/watched/Trip_800px/photo.png", .placed) else { return XCTFail("left alone") }
    XCTAssertEqual(preset.inherited.width, 800)
    guard case .run = arrival("/tmp/watched/Trip_800px/photo_privacy.png", .placed, renamed: true) else { return XCTFail("left alone") }
  }

  /// A folder given words is a rename too: with names not asking, it is not
  /// converted whole. It is a named subfolder from then on.
  func test_whereNamesDoNotAsk_aRenamedFolderIsNotTakenWhole() throws {
    let worded = try folder("delivery_privacy")
    XCTAssertFalse(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: true, renamed: true, namesAsk: false))
    XCTAssertTrue(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: true, renamed: true, namesAsk: true))
    XCTAssertTrue(Arrival.takesWhole(worded, presets: [], onlyWhenRenamed: false, renamed: false, namesAsk: true))
  }

  /// The row says when, in the folder's own sentence.
  func test_theRowSaysWhen() {
    XCTAssertEqual(every.map { watched($0).arrivalSentence }, [
      "When files arrive in /tmp/watched",
      "When files are renamed in /tmp/watched",
      "When files are renamed in /tmp/watched",
      "When files are put in a named subfolder of /tmp/watched",
    ])
  }

  /// A file written by hand that says nothing asks, where not everything
  /// is converted, would convert nothing and show as Everything: a name asks.
  func test_aSavedFolderWhereNothingAsks_isReadAsRenamedFiles() throws {
    let read = try decode(#","onlyWhenRenamed":true,"namedSubfoldersAsk":false,"namesAsk":false"#)
    XCTAssertEqual(read.converts, .renamed)
    XCTAssertTrue(read.namesAsk)
  }

  // MARK: - Something to put a file into

  /// Only what is put into a named subfolder, with no subfolder watched, is
  /// a folder that converts nothing. The tick asks for the named ones; and
  /// with none watched again, a name asks again.
  func test_placedOnly_needsASubfolderToBeWatched() {
    typealias Subfolders = MonitoredFolder.Subfolders
    XCTAssertEqual(Subfolders.allCases.map { Converts.placed.subfolders(from: $0) }, [.named, .named, .all])
    for other in [Converts.everything, .renamedOrPlaced, .renamed] {
      XCTAssertEqual(Subfolders.allCases.map { other.subfolders(from: $0) }, Subfolders.allCases, "\(other.title)")
    }
    XCTAssertEqual(every.map { Subfolders.none.converts(from: $0) }, [.everything, .renamedOrPlaced, .renamed, .renamedOrPlaced])
    for watching in [Subfolders.named, .all] {
      XCTAssertEqual(every.map { watching.converts(from: $0) }, every, watching.title)
    }
  }

  /// A folder keeps to it, whichever of the two is changed.
  func test_aFolderIsNeverLeftConvertingNothing() {
    var folder = watched(.renamedOrPlaced, .none)
    XCTAssertEqual(folder.subfolders, .none, "a name asks: nothing to change")

    folder.converts = .placed
    XCTAssertEqual(folder.subfolders, .named)
    XCTAssertEqual(folder.converts, .placed)

    folder.subfolders = .none
    XCTAssertEqual(folder.converts, .renamedOrPlaced)
    XCTAssertEqual(folder.subfolders, .none)

    folder.subfolders = .all
    folder.converts = .placed
    XCTAssertEqual(folder.subfolders, .all, "one is watched already")
    XCTAssertEqual(folder.converts, .placed)
  }

  /// And one saved that way, by hand or by a version before: a name asks.
  func test_aSavedFolderForPlacedOnly_withNoSubfoldersWatched_isReadWithNamesAskingToo() throws {
    let read = try decode(#","subfolders":"none","onlyWhenRenamed":true,"namedSubfoldersAsk":true,"namesAsk":false"#)
    XCTAssertEqual(read.converts, .renamedOrPlaced)
    XCTAssertEqual(read.subfolders, .none)
  }

  /// Reading a folder that needs nothing put right changes nothing in it.
  func test_aSavedFolderThatConvertsEverything_isReadAsItWasWritten() throws {
    let read = try decode(#","includeSubfolders":true"#)
    XCTAssertEqual(read.converts, .everything)
    XCTAssertFalse(read.namedSubfoldersAsk, "as it was before there was the choice")
  }

  /// `_once` says for one folder what Renamed files says for all: there a
  /// name asks, and the folder given its words is converted the once, with
  /// Renamed files not ticked too.
  func test_placedOnly_aFolderThatSaysOnce_isStillAOneOff() throws {
    guard case .run = arrival("/tmp/watched/Trip_800px_once/photo_privacy.png", .placed, renamed: true) else { return XCTFail("left alone") }
    XCTAssertEqual(arrival("/tmp/watched/Trip_800px_once/photo.png", .placed), .leave)

    let single = try folder("delivery_privacy_once")
    XCTAssertTrue(Arrival.takesWhole(single, presets: [], onlyWhenRenamed: true, renamed: true, namesAsk: false))
    XCTAssertFalse(Arrival.takesWhole(single, presets: [], onlyWhenRenamed: true, renamed: false, namesAsk: false))
  }

  // MARK: - Said by one subfolder for itself: _always, _once

  /// Words for a folder: taken out of its name with the others, and the
  /// words beside them are read as they were.
  func test_alwaysAndOnce_areWordsInAFoldersName() {
    XCTAssertEqual(PathWords.plain("Trip_800px_always"), "Trip")
    XCTAssertEqual(PathWords.plain("Trip_once_800px"), "Trip")
    XCTAssertEqual(PathWords.plain("Trip_Always"), "Trip")
    XCTAssertTrue(Arrival.says(folderNamed: "Trip_800px_once", presets: []))
    XCTAssertEqual(NameTokens.read(folder: "Trip_800px_always", for: .png).width, 800)
    XCTAssertEqual(NameTokens.read(folder: "Trip_once_800px", for: .png).width, 800)
  }

  /// In a file's name they are not words: `once.png`, `photo_always.png` are
  /// what somebody called a file.
  func test_inAFilesName_theyAreAName() {
    XCTAssertTrue(NameTokens.read("photo_800px_always.png").isEmpty)
    XCTAssertEqual(NameTokens.read("photo_always_800px.png").width, 800)
    XCTAssertEqual(NameTokens.read("photo_once.png"), NameTokens.Read())
  }

  func test_theNearestFolderSaysHowLongItAsks_andTheWatchedOneDoesNot() {
    XCTAssertEqual(PathWords(folders: ["watched", "Trip_800px_always"]).lasting(), .always)
    XCTAssertEqual(PathWords(folders: ["watched", "Trip_800px_once"]).lasting(), .once)
    XCTAssertEqual(PathWords(folders: ["watched", "A_800px_once", "B_always"]).lasting(), .always)
    XCTAssertEqual(PathWords(folders: ["watched", "A_800px_once", "B"]).lasting(), .once)
    XCTAssertNil(PathWords(folders: ["watched", "Trip_800px"]).lasting())
    XCTAssertNil(PathWords(folders: ["Inbox_always"]).lasting(), "where things arrive, not what is asked")
    XCTAssertNil(PathWords(folders: ["watched", "always_Trip"]).lasting(), "only the words at the end are words")
  }

  /// `_always`: what lands in it is converted, where the folder's menu says
  /// only renames count everywhere.
  func test_always_whatLandsIsDone_whateverTheMenuSays() throws {
    for converts in every {
      guard case .run(let preset) = arrival("/tmp/watched/Trip_800px_always/photo.png", converts) else { return XCTFail("left alone: \(converts)") }
      XCTAssertEqual(preset.inherited.width, 800, "\(converts)")
    }
  }

  /// `_once`: what lands in it is left alone, where the menu says a named
  /// subfolder asks, and where it says everything that arrives is converted.
  func test_once_whatLandsIsLeftAlone_whateverTheMenuSays() {
    for converts in every {
      XCTAssertEqual(arrival("/tmp/watched/Trip_800px_once/photo.png", converts), .leave, "\(converts)")
    }
  }

  /// Renamed in it, a file is still done what its name and the folder's say.
  func test_once_aFileRenamedThere_isDone() throws {
    guard case .run(let preset) = arrival("/tmp/watched/Trip_800px_once/photo_privacy.png", .renamedOrPlaced, renamed: true) else { return XCTFail("left alone") }
    XCTAssertEqual(preset.inherited.width, 800)
  }

  /// `_always` by itself asks nothing: there is nothing to do to the file.
  func test_always_withNothingElseInTheName_asksNothing() {
    XCTAssertEqual(arrival("/tmp/watched/Trip_always/photo.png", .renamed), .leave)
  }

  /// A folder dropped on Forge, or renamed and taken whole, is converted
  /// once to the bottom: there `_once` on a folder inside it is only a name.
  func test_inAFolderConvertedWhole_onceIsNotHeard() throws {
    let url = URL(fileURLWithPath: "/tmp/Trip/day_800px_once/photo.png")
    let found = Arrival.of(url, folderPreset: nil, presets: [], onlyWhenRenamed: false, in: PathWords(file: url, root: URL(fileURLWithPath: "/tmp/Trip")))
    guard case .run(let preset) = found else { return XCTFail("left alone") }
    XCTAssertEqual(preset.inherited.width, 800)
  }

  // MARK: - The command line

  private func watch(_ arguments: String...) throws -> ForgeCommand.Watch {
    try XCTUnwrap(ForgeCommand.Watch.parse(["/tmp/in", "--to", "jpeg", "--out", "/tmp/out"] + arguments) as ForgeCommand.Watch)
  }

  /// `--only-renamed` with every subfolder watched wanted a rename everywhere,
  /// and still does. With the named ones watched, their names are the asking.
  func test_theCommandLine_goesByWhichSubfoldersAreWatched() throws {
    XCTAssertFalse(try watch("--only-renamed", "--recursive").namedSubfoldersAsk)
    XCTAssertFalse(try watch("--only-renamed", "--subfolders", "all").namedSubfoldersAsk)
    XCTAssertTrue(try watch("--only-renamed", "--subfolders", "named").namedSubfoldersAsk)
  }
}

/// The watcher itself, on a real folder.
final class SubfolderWatcherTests: BaseTestCase {
  private func watch(_ watched: URL, _ mode: MonitoredFolder.Subfolders) async throws -> (MonitoredFolderWatcher, Arrived) {
    let seen = Arrived(), watcher = MonitoredFolderWatcher()
    try await watcher.startWatching(
      folder: MonitoredFolder(url: watched, ruleId: UUID(), destinationMode: .copyTo, subfolders: mode),
      takesWhole: Arrival.wholeFolders(presets: [], memory: nil),
      says: { Arrival.says(folderNamed: $0, presets: []) }
    ) { url in await seen.add(url) }
    return (watcher, seen)
  }

  private func picture(_ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Fixture.image(at: url, width: 32, height: 32)
  }

  func test_named_whatLandsInANamedSubfolderArrives_andInAnotherDoesNot() async throws {
    let watched = try folder("watched")
    _ = try folder("watched/Trip_100px/day one")
    _ = try folder("watched/Trip")
    try await longThere()
    let (watcher, seen) = try await watch(watched, .named)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try picture(watched.appendingPathComponent("Trip/plain.png"))
    try picture(watched.appendingPathComponent("Trip_100px/named.png"))
    try picture(watched.appendingPathComponent("Trip_100px/day one/deeper.png"))
    try picture(watched.appendingPathComponent("top.png"))

    _ = try await seen.wait(for: 3, timeout: 10)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let all = await seen.all()
    XCTAssertEqual(Set(all.map(\.lastPathComponent)), ["named.png", "deeper.png", "top.png"])
  }

  func test_none_aNamedSubfolderIsNotLookedInto() async throws {
    let watched = try folder("watched")
    _ = try folder("watched/Trip_100px")
    try await longThere()
    let (watcher, seen) = try await watch(watched, .none)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try picture(watched.appendingPathComponent("Trip_100px/named.png"))
    try picture(watched.appendingPathComponent("top.png"))

    _ = try await seen.wait(for: 1, timeout: 10)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let all = await seen.all()
    XCTAssertEqual(all.map(\.lastPathComponent), ["top.png"])
  }

  /// A folder that says nothing, dragged in: with all subfolders watched its
  /// files arrive one by one; with only the named ones, none of them does.
  func test_named_aFolderThatSaysNothingMovedIn_isNotLookedInside() async throws {
    let watched = try folder("watched"), outside = try folder("album")
    try picture(outside.appendingPathComponent("one.png"))
    let (watcher, seen) = try await watch(watched, .named)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try FileManager.default.moveItem(at: outside, to: watched.appendingPathComponent("album"))
    try picture(watched.appendingPathComponent("top.png"))

    _ = try await seen.wait(for: 1, timeout: 10)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let all = await seen.all()
    XCTAssertEqual(all.map(\.lastPathComponent), ["top.png"])
  }

  /// One whose name says something is still handed over whole when it turns
  /// up, as it was: the files in it are not also handed over one by one.
  func test_named_aFolderWithWordsMovedIn_isStillHandedOverWhole() async throws {
    let watched = try folder("watched"), outside = try folder("album_privacy")
    try picture(outside.appendingPathComponent("one.png"))
    try picture(outside.appendingPathComponent("two.png"))
    let (watcher, seen) = try await watch(watched, .named)
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try FileManager.default.moveItem(at: outside, to: watched.appendingPathComponent("album_privacy"))

    _ = try await seen.wait(for: 1, timeout: 10)
    try await Task.sleep(nanoseconds: 2_000_000_000)
    let all = await seen.all()
    XCTAssertEqual(all.map(\.lastPathComponent), ["album_privacy"])
  }

  /// With nobody to say which names say something, none does.
  func test_named_withNobodyToAsk_watchesTheFolderOnly() async throws {
    let watched = try folder("watched")
    _ = try folder("watched/Trip_100px")
    try await longThere()
    let seen = Arrived(), watcher = MonitoredFolderWatcher()
    try await watcher.startWatching(
      folder: MonitoredFolder(url: watched, ruleId: UUID(), destinationMode: .copyTo, subfolders: .named)
    ) { url in await seen.add(url) }
    defer { watcher.stop() }

    try await Task.sleep(nanoseconds: 700_000_000)
    try picture(watched.appendingPathComponent("Trip_100px/named.png"))
    try picture(watched.appendingPathComponent("top.png"))

    _ = try await seen.wait(for: 1, timeout: 10)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let all = await seen.all()
    XCTAssertEqual(all.map(\.lastPathComponent), ["top.png"])
  }
}

private actor Arrived {
  private var urls: [URL] = []
  func add(_ url: URL) { urls.append(url) }
  func all() -> [URL] { urls }
  func wait(for count: Int, timeout: TimeInterval) async throws -> [URL] {
    let deadline = Date().addingTimeInterval(timeout)
    while urls.count < count, Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
    return urls
  }
}

/// The whole of it in the app: a folder watched for names, as the Desktop is.
@MainActor
final class SubfoldersInTheAppTests: BaseTestCase {
  private var model: AppModel!
  private var home: URL!

  private func watch(_ mode: MonitoredFolder.Subfolders) throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    model.discard = { try FileManager.default.removeItem(at: $0) }
    home = try folder("watched")
    model.addFolder(url: home, presetID: AppModel.noPreset, mode: .copyTo, destination: home, subfolders: mode, converts: .renamedOrPlaced)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    self.model = model
  }

  private func waitFor(_ seconds: Double = 12, _ done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
  }

  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  /// Made somewhere else and moved in, the way a file is dragged there.
  private func drop(_ name: String, into place: URL) throws -> URL {
    let made = try Fixture.image(at: try folder("elsewhere").appendingPathComponent(UUID().uuidString + ".png"), width: 400, height: 300)
    let landed = place.appendingPathComponent(name)
    try FileManager.default.moveItem(at: made, to: landed)
    return landed
  }

  func test_named_aPictureDroppedIntoANamedSubfolder_isDoneWhatTheFolderSays() async throws {
    _ = try folder("watched/Trip_100px")
    _ = try folder("watched/Trip")
    try await longThere()
    try watch(.named)
    try await Task.sleep(nanoseconds: 800_000_000)

    let plain = try drop("plain.png", into: home.appendingPathComponent("Trip"))
    let top = try drop("top.png", into: home)
    let named = try drop("photo.png", into: home.appendingPathComponent("Trip_100px"))

    try await waitFor { self.width(of: named) == 100 }
    XCTAssertEqual(width(of: named), 100)
    XCTAssertEqual(contents(of: home.appendingPathComponent("Trip_100px")), ["photo.png"], "where it was, under the name it had")
    try await Task.sleep(nanoseconds: 1_500_000_000)
    XCTAssertEqual(width(of: plain), 400, "a subfolder that says nothing is not watched")
    XCTAssertEqual(width(of: top), 400, "and on the folder itself only a rename asks, as before")
    XCTAssertNil(model.lastError)
  }

  /// A preset's copies "next to it" are next to the file, in the subfolder it
  /// arrived in: not gathered at the top of the watched folder.
  func test_aPresetsCopyNextToIt_landsInTheSubfolderTheFileCameTo() async throws {
    _ = try folder("watched/Trip")
    try await longThere()
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    model.discard = { try FileManager.default.removeItem(at: $0) }
    let preset = RulePreset.make(format: .jpeg, category: .image)
    model.savePreset(preset)
    home = try folder("watched")
    let made = MonitoredFolder(url: home, ruleId: AppModel.noPreset, destinationMode: .copyTo, destinationURL: nil, subfolders: .all)
      .making(preset.id, backsUp: true)
    model.addFolder(url: home, presetID: preset.id, mode: made.destinationMode, destination: made.destinationURL, subfolders: .all, converts: .everything)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    self.model = model
    try await Task.sleep(nanoseconds: 800_000_000)

    _ = try drop("deep.png", into: home.appendingPathComponent("Trip"))
    try await waitFor { self.contents(of: self.home.appendingPathComponent("Trip")).contains("deep.jpeg") }
    XCTAssertEqual(contents(of: home.appendingPathComponent("Trip")), ["deep.jpeg", "deep.png"])
    XCTAssertFalse(contents(of: home).contains("deep.jpeg"), "not at the top of the watched folder")
    XCTAssertNil(model.lastError)
  }

  /// Changed while Forge runs, for a folder that was there already: what
  /// arrives next is heard the new way, and the choice is kept.
  func test_theChoiceIsChangedWhileWatching_andKept() async throws {
    _ = try folder("watched/Trip_100px")
    try await longThere()
    try watch(.none)
    try await Task.sleep(nanoseconds: 800_000_000)

    let early = try drop("early.png", into: home.appendingPathComponent("Trip_100px"))
    try await Task.sleep(nanoseconds: 2_500_000_000)
    XCTAssertEqual(width(of: early), 400, "no subfolder is watched yet")

    model.setSubfolders(try XCTUnwrap(model.folders.first), .named)
    XCTAssertEqual(model.folders.first?.subfolders, .named)
    XCTAssertEqual(model.folders.first?.isActive, true)
    XCTAssertTrue(model.folders.first?.onlyWhenRenamed == true, "nothing else about it changed")
    try await Task.sleep(nanoseconds: 1_200_000_000)

    let late = try drop("late.png", into: home.appendingPathComponent("Trip_100px"))
    try await waitFor { self.width(of: late) == 100 }
    XCTAssertEqual(width(of: late), 100)
    XCTAssertEqual(width(of: early), 400, "what was there before the change is not gone back for")

    var kept: [MonitoredFolder] = []
    let end = Date().addingTimeInterval(5)
    while kept.map(\.subfolders) != [.named], Date() < end {
      kept = (try? await store.loadMonitoredFolders()) ?? []
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    XCTAssertEqual(kept.map(\.subfolders), [.named])
    XCTAssertNil(model.lastError)
  }

  func test_theDesktopAndDownloads_canBeChangedLikeAnyOther() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    let desk = try folder("Desktop")
    model.addFolder(url: desk, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none, converts: .renamedOrPlaced)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }

    for mode in [MonitoredFolder.Subfolders.all, .named, .none] {
      model.setSubfolders(try XCTUnwrap(model.folders.first), mode)
      XCTAssertEqual(model.folders.first?.subfolders, mode)
    }
    XCTAssertEqual(model.folders.first?.ruleId, AppModel.noPreset)
    XCTAssertNil(model.lastError)
  }

  /// Switched off, a folder is changed all the same, and stays off.
  func test_aFolderThatIsOff_isChanged_andStaysOff() throws {
    try watch(.none)
    let folder = try XCTUnwrap(model.folders.first)
    model.toggleFolder(folder, active: false)

    model.setSubfolders(folder, .all)

    XCTAssertEqual(model.folders.first?.subfolders, .all)
    XCTAssertEqual(model.folders.first?.isActive, false)
  }

  /// And the tick that brings the named subfolders with it, the same.
  func test_aFolderThatIsOff_tickedForPlacedOnly_isChanged_andStaysOff() throws {
    try watch(.none)
    let folder = try XCTUnwrap(model.folders.first)
    model.toggleFolder(folder, active: false)

    model.setConverts(folder, .placed)

    XCTAssertEqual(model.folders.first?.subfolders, .named)
    XCTAssertEqual(model.folders.first?.converts, .placed)
    XCTAssertEqual(model.folders.first?.isActive, false)
  }

  /// `_help` typed in a subfolder that is watched is the folder's to answer,
  /// once; in one that is not, it is answered here as anywhere else.
  func test_aHandRenameInANamedSubfolder_isTheFoldersToHear_andInAPlainOneItIsNot() async throws {
    let inNamed = try Fixture.image(at: try folder("watched/Trip_100px").appendingPathComponent("b_help.png"), width: 40, height: 30)
    let inPlain = try Fixture.image(at: try folder("watched/Trip").appendingPathComponent("c_help.png"), width: 40, height: 30)
    try await longThere()
    try watch(.named)

    await model.renamedByHand(inNamed, before: "b.png")
    XCTAssertNil(model.help.current, "left to the folder that watches it")
    XCTAssertTrue(exists(inNamed))

    await model.renamedByHand(inPlain, before: "c.png")
    XCTAssertEqual(model.help.current?.file?.lastPathComponent, "c.png")
    XCTAssertEqual(contents(of: home.appendingPathComponent("Trip")), ["c.png"])
  }

  /// What Forge does without being asked - a HEIC download made a JPEG -
  /// keeps out of what a watched folder is going to do: also in a subfolder
  /// watched for its name, and not in one that is not watched.
  func test_whatLandsInANamedSubfolder_isSpokenFor_andInAPlainOneItIsNot() throws {
    try watch(.named)
    XCTAssertTrue(model.isSpokenFor(home.appendingPathComponent("Trip_100px/photo.png")))
    XCTAssertFalse(model.isSpokenFor(home.appendingPathComponent("Trip/photo.png")))
    XCTAssertFalse(model.isSpokenFor(home.appendingPathComponent("photo.png")), "only renames count there, and this one asks nothing")
    XCTAssertTrue(model.isSpokenFor(home.appendingPathComponent("photo_100px.png")))

    model.toggleFolder(try XCTUnwrap(model.folders.first), active: false)
    XCTAssertFalse(model.isSpokenFor(home.appendingPathComponent("Trip_100px/photo.png")), "switched off, it does nothing to it")
  }

  // MARK: - When it is converted, changed while watching

  /// Renamed files only: what is put into `Trip_100px` is left alone. Changed
  /// to the other, the next one is converted as it lands, and it is kept.
  func test_whenItIsConverted_isChangedWhileWatching_andKept() async throws {
    let place = try folder("watched/Trip_100px")
    try await longThere()
    try watch(.named)
    let folder = try XCTUnwrap(model.folders.first)
    model.setConverts(folder, .renamed)
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertFalse(model.isSpokenFor(place.appendingPathComponent("photo.png")))

    let first = try drop("first.png", into: place)
    try await Task.sleep(nanoseconds: 2_500_000_000)
    XCTAssertEqual(width(of: first), 400, "nobody renamed it")
    let kept = try await store.loadMonitoredFolders().first?.converts
    XCTAssertEqual(kept, .renamed)

    model.setConverts(folder, .renamedOrPlaced)
    let second = try drop("second.png", into: place)
    try await waitFor { self.width(of: second) == 100 }
    XCTAssertEqual(width(of: second), 100)
    let keptAfter = try await store.loadMonitoredFolders().first?.converts
    XCTAssertEqual(keptAfter, .renamedOrPlaced)
    XCTAssertEqual(model.folders.first?.subfolders, .named, "nothing else about it changed")
  }

  /// One subfolder says for itself what the menu says for all of them.
  func test_aSubfolderCalledAlwaysOrOnce_goesItsOwnWay() async throws {
    let magic = try folder("watched/Trip_100px_always"), single = try folder("watched/Other_100px_once")
    try await longThere()
    try watch(.named)
    let folder = try XCTUnwrap(model.folders.first)
    model.setConverts(folder, .renamed)
    try await Task.sleep(nanoseconds: 800_000_000)

    let inMagic = try drop("photo.png", into: magic)
    try await waitFor { self.width(of: inMagic) == 100 }
    XCTAssertEqual(width(of: inMagic), 100, "the menu wants a rename, and this one says always")

    model.setConverts(folder, .renamedOrPlaced)
    let inSingle = try drop("photo.png", into: single)
    let again = try drop("again.png", into: magic)
    try await waitFor { self.width(of: again) == 100 }
    XCTAssertEqual(width(of: again), 100)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    XCTAssertEqual(width(of: inSingle), 400, "the menu says a named subfolder asks, and this one says once")
    XCTAssertTrue(model.isSpokenFor(magic.appendingPathComponent("x.png")))
    XCTAssertFalse(model.isSpokenFor(single.appendingPathComponent("x.png")))
  }

  /// Only Files put in a named subfolder ticked: a file renamed on the
  /// folder itself is left alone, a folder renamed with files in it is not
  /// converted whole, and what is then put into it is.
  func test_placedOnly_inTheApp() async throws {
    let plain = try folder("watched/album")
    let inside = try Fixture.image(at: plain.appendingPathComponent("inside.png"), width: 400, height: 300)
    try await longThere()
    try watch(.named)
    model.setConverts(try XCTUnwrap(model.folders.first), .placed)
    try await Task.sleep(nanoseconds: 800_000_000)

    let top = try drop("top.png", into: home), named = home.appendingPathComponent("top_100px.png")
    try await Task.sleep(nanoseconds: 800_000_000)
    try FileManager.default.moveItem(at: top, to: named)
    let album = home.appendingPathComponent("album_100px")
    try FileManager.default.moveItem(at: plain, to: album)
    try await Task.sleep(nanoseconds: 3_000_000_000)
    let put = try drop("put.png", into: album)

    try await waitFor { self.width(of: put) == 100 }
    XCTAssertEqual(width(of: put), 100)
    XCTAssertEqual(width(of: named), 400, "its name asks nothing here")
    XCTAssertEqual(width(of: album.appendingPathComponent(inside.lastPathComponent)), 400, "the folder was not converted whole")
    XCTAssertEqual(contents(of: home), ["album_100px", "top_100px.png"])
    XCTAssertFalse(model.isSpokenFor(named))
  }

  /// Only what is put into a named subfolder, chosen where no subfolder is
  /// watched: the named ones are watched from then, and what is put into
  /// one is done. No subfolder watched again, a name asks again. Both kept.
  func test_placedOnly_chosenWithNoSubfoldersWatched_watchesTheNamedOnes() async throws {
    let place = try folder("watched/Trip_100px")
    try await longThere()
    try watch(.none)
    model.setConverts(try XCTUnwrap(model.folders.first), .placed)
    XCTAssertEqual(model.folders.first?.subfolders, .named)
    XCTAssertEqual(model.folders.first?.converts, .placed)
    try await Task.sleep(nanoseconds: 800_000_000)

    let put = try drop("put.png", into: place)
    try await waitFor { self.width(of: put) == 100 }
    XCTAssertEqual(width(of: put), 100)
    let kept = try await store.loadMonitoredFolders().first
    XCTAssertEqual(kept?.subfolders, .named)
    XCTAssertEqual(kept?.converts, .placed)

    model.setSubfolders(try XCTUnwrap(model.folders.first), .none)
    XCTAssertEqual(model.folders.first?.converts, .renamedOrPlaced)
    var keptAfter: MonitoredFolder?
    let end = Date().addingTimeInterval(5)
    while keptAfter?.subfolders != MonitoredFolder.Subfolders.none, Date() < end {
      keptAfter = try await store.loadMonitoredFolders().first
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    XCTAssertEqual(keptAfter?.subfolders, MonitoredFolder.Subfolders.none)
    XCTAssertEqual(keptAfter?.converts, .renamedOrPlaced)
  }

  /// Where watching the named ones would take in another watched folder,
  /// the tick is refused with them, and says why.
  func test_placedOnly_thatWouldTakeInAnotherWatchedFolder_isRefused() throws {
    try watch(.none)
    let inside = try folder("watched/Trip_100px")
    model.addFolder(url: inside, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)
    XCTAssertEqual(model.folders.count, 2)
    model.lastError = nil

    model.setConverts(try XCTUnwrap(model.folders.first), .placed)

    XCTAssertEqual(model.folders.first?.subfolders, MonitoredFolder.Subfolders.none)
    XCTAssertEqual(model.folders.first?.converts, .renamedOrPlaced)
    XCTAssertEqual(model.lastError?.contains("twice"), true, model.lastError ?? "nothing said")
  }

  /// Added that way, it begins with its named subfolders watched.
  func test_aFolderAddedForPlacedOnly_watchesItsNamedSubfolders() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    model.addFolder(url: try folder("watched"), presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none, converts: .placed)
    XCTAssertEqual(model.folders.map(\.subfolders), [.named])
    XCTAssertEqual(model.folders.map(\.converts), [.placed])
  }

  func test_whenItIsConverted_forAFolderThatIsNoLongerThere_doesNothing() throws {
    try watch(.named)
    var gone = try XCTUnwrap(model.folders.first)
    gone.id = UUID()
    model.setConverts(gone, .everything)
    XCTAssertEqual(model.folders.map(\.converts), [.renamedOrPlaced])
  }

  // MARK: - Never twice

  /// Another watched folder inside what the choice would take in: everything
  /// in it would be converted twice.
  func test_aChoiceThatWouldTakeInAnotherWatchedFolder_isRefused() throws {
    try watch(.none)
    let inside = try folder("watched/Trip_100px")
    model.addFolder(url: inside, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)
    XCTAssertEqual(model.folders.count, 2)
    let outer = try XCTUnwrap(model.folders.first)

    for mode in [MonitoredFolder.Subfolders.named, .all] {
      model.lastError = nil
      model.setSubfolders(outer, mode)
      XCTAssertEqual(model.folders.first?.subfolders, MonitoredFolder.Subfolders.none, "\(mode)")
      XCTAssertEqual(model.lastError?.contains("twice"), true, model.lastError ?? "nothing said")
      XCTAssertEqual(model.lastError?.contains("Trip_100px"), true, model.lastError ?? "")
    }
  }

  /// The other way round: a folder added around one that is watched already.
  /// Watching no subfolders it takes nothing of the other's, and is let in.
  func test_aFolderAddedAroundOneAlreadyWatched_isRefused_whereItWouldTakeItIn() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let outer = try folder("watched"), named = try folder("watched/Trip_100px")
    model.addFolder(url: named, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)

    for mode in [MonitoredFolder.Subfolders.named, .all] {
      model.lastError = nil
      model.addFolder(url: outer, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: mode)
      XCTAssertEqual(model.folders.map(\.url.lastPathComponent), ["Trip_100px"], "\(mode)")
      XCTAssertEqual(model.lastError?.contains("twice"), true, model.lastError ?? "nothing said")
      XCTAssertEqual(model.lastError?.contains("Trip_100px"), true, model.lastError ?? "")
    }

    model.lastError = nil
    model.addFolder(url: outer, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)
    XCTAssertEqual(model.folders.map(\.url.lastPathComponent), ["Trip_100px", "watched"])
    XCTAssertNil(model.lastError)
  }

  /// Around a watched folder whose name says nothing, Named only is let in.
  func test_aFolderAddedAroundAPlainWatchedOne_withNamedOnly_isLetIn() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let outer = try folder("watched"), plain = try folder("watched/Trip")
    model.addFolder(url: plain, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)

    model.addFolder(url: outer, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .named)

    XCTAssertEqual(model.folders.count, 2)
    XCTAssertNil(model.lastError)
  }

  // MARK: - A preset made since

  /// A watcher is told which names say something when it begins. A preset
  /// made after that, and a subfolder called by its word: heard from then on,
  /// without the folder being switched off and on.
  func test_aPresetMadeWhileWatching_makesASubfolderCalledByItsWordHeard() async throws {
    let place = try folder("watched/Trip_small")
    try await longThere()
    try watch(.named)
    try await Task.sleep(nanoseconds: 800_000_000)

    var small = RulePreset(name: "Small", description: "", category: .image, actions: [.resize(width: 100, height: nil, fitMode: .proportional)])
    small.nameTrigger = "small"
    model.savePreset(small)
    try await Task.sleep(nanoseconds: 1_000_000_000)
    let dropped = try drop("photo.png", into: place)

    try await waitFor { self.width(of: dropped) == 100 }
    XCTAssertEqual(width(of: dropped), 100)
    XCTAssertNil(model.lastError)
  }

  /// And one taken away: its word is a name again, and a folder that
  /// converts whatever arrives no longer does it to what lands in `Trip_small`.
  func test_aPresetDeletedWhileWatching_itsWordIsANameAgain() async throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    var small = RulePreset(name: "Small", description: "", category: .image, actions: [.quality(level: 70)])
    small.nameTrigger = "small"
    let tiny = RulePreset(name: "Tiny", description: "", category: .image, actions: [.resize(width: 100, height: nil, fitMode: .proportional)])
    model.savePreset(small)
    model.savePreset(tiny)
    let watched = try folder("watched"), place = try folder("watched/Trip_small"), out = try folder("out")
    try await longThere()
    model.addFolder(url: watched, presetID: tiny.id, mode: .copyTo, destination: out, subfolders: .named)
    try await Task.sleep(nanoseconds: 800_000_000)

    model.deletePreset(small)
    try await Task.sleep(nanoseconds: 1_000_000_000)
    _ = try drop("inside.png", into: place)
    _ = try drop("top.png", into: watched)

    try await waitFor { !self.contents(of: out).isEmpty }
    try await Task.sleep(nanoseconds: 2_000_000_000)
    XCTAssertEqual(contents(of: out), ["top-100.png"], "the folder is still watched, and nobody is called small any more")
  }

  func test_namedOnly_leavesRoomForAWatchedFolderInAPlainSubfolder() throws {
    try watch(.none)
    let inside = try folder("watched/Trip")
    model.addFolder(url: inside, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)

    model.setSubfolders(try XCTUnwrap(model.folders.first), .named)

    XCTAssertEqual(model.folders.first?.subfolders, .named)
    XCTAssertNil(model.lastError)
  }

  func test_aFolderInsideANamedSubfolderOfOneWatchedThatWay_isRefused_andInAPlainOneIsNot() throws {
    try watch(.named)
    let named = try folder("watched/Trip_100px"), plain = try folder("watched/Trip")

    model.addFolder(url: named, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)
    XCTAssertEqual(model.folders.count, 1)
    XCTAssertEqual(model.lastError?.contains("twice"), true, model.lastError ?? "nothing said")

    model.lastError = nil
    model.addFolder(url: plain, presetID: AppModel.noPreset, mode: .overwrite, destination: nil, subfolders: .none)
    XCTAssertEqual(model.folders.count, 2)
    XCTAssertNil(model.lastError)
  }

  func test_changingAFolderThatIsNoLongerThere_doesNothing() throws {
    try watch(.none)
    let gone = MonitoredFolder(url: URL(fileURLWithPath: "/tmp/never"), ruleId: UUID(), destinationMode: .copyTo)
    model.setSubfolders(gone, .all)
    XCTAssertEqual(model.folders.map(\.subfolders), [.none])
  }
}
