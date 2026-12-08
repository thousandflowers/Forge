import XCTest
@testable import Forge

/// The Folders pane asks When, In subfolders too, Makes and Goes to. Every
/// folder there is reads as one answer to each, and the answers write it back
/// as it was: nothing a folder could do before is lost.
final class FolderChoicesTests: XCTestCase {
  private typealias When = MonitoredFolder.When
  private let root = URL(fileURLWithPath: "/tmp/in", isDirectory: true)

  private func folder(
    _ converts: MonitoredFolder.Converts, _ subfolders: MonitoredFolder.Subfolders, preset: UUID = AppModel.noPreset
  ) -> MonitoredFolder {
    var folder = MonitoredFolder(url: root, ruleId: preset, destinationMode: .copyTo, destinationURL: nil, subfolders: subfolders)
    folder.converts = converts
    return folder
  }

  override func tearDown() {
    WordMark.current = WordMark.usual
    super.tearDown()
  }

  // MARK: - When, both ways

  func test_eachWhen_isOneConverts_andBack() {
    for when in When.allCases {
      XCTAssertEqual(When(when.converts), when, "\(when)")
    }
    XCTAssertEqual(When(.everything), .anything)
    XCTAssertEqual(When(.renamed), .renamed)
    XCTAssertEqual(When(.placed), .lands)
    XCTAssertEqual(When(.renamedOrPlaced), .renamedOrLands)
  }

  /// Every folder there can be, read and written back, is the same folder.
  func test_everyFolderThereIs_readAndWrittenBack_isTheSame() {
    for converts in [MonitoredFolder.Converts.everything, .renamed, .placed, .renamedOrPlaced] {
      for subfolders in MonitoredFolder.Subfolders.allCases {
        let before = folder(converts, subfolders)
        let choice = before.choice
        let after = before.with(choice)
        XCTAssertEqual(after.converts, before.converts, "\(converts) \(subfolders)")
        XCTAssertEqual(after.subfolders, before.subfolders, "\(converts) \(subfolders)")
      }
    }
  }

  func test_whatTheBoxSays() {
    XCTAssertEqual(folder(.everything, .none).choice, .init(when: .anything, inSubfolders: false, subfolders: .none))
    XCTAssertEqual(folder(.everything, .all).choice, .init(when: .anything, inSubfolders: true, subfolders: .all))
    XCTAssertEqual(folder(.everything, .named).choice, .init(when: .anything, inSubfolders: true, subfolders: .named))
    XCTAssertEqual(folder(.renamedOrPlaced, .none).choice, .init(when: .renamedOrLands, inSubfolders: false, subfolders: .none))
    // Only into a named subfolder: those are watched whatever the box says.
    XCTAssertEqual(folder(.placed, .named).choice, .init(when: .lands, inSubfolders: false, subfolders: .named))
    XCTAssertEqual(folder(.placed, .all).choice, .init(when: .lands, inSubfolders: true, subfolders: .all))
  }

  // MARK: - Changing one answer

  func test_tickingSubfolders_takesTheOnesThatAsk_whereANameAsks_andAllOtherwise() {
    XCTAssertEqual(folder(.renamed, .none).choice.ticking(true).subfolders, .named)
    XCTAssertEqual(folder(.renamedOrPlaced, .none).choice.ticking(true).subfolders, .named)
    XCTAssertEqual(folder(.everything, .none).choice.ticking(true).subfolders, .all)
    XCTAssertEqual(folder(.placed, .named).choice.ticking(true).subfolders, .all)
    XCTAssertEqual(folder(.placed, .all).choice.ticking(false).subfolders, .named)
    XCTAssertEqual(folder(.everything, .all).choice.ticking(false).subfolders, .none)
  }

  func test_anotherWhen_keepsTheBoxAsItWas() {
    let ticked = folder(.renamed, .all).choice.choosing(.anything)
    XCTAssertEqual(ticked, .init(when: .anything, inSubfolders: true, subfolders: .all))
    let named = folder(.renamed, .named).choice.choosing(.lands)
    XCTAssertEqual(named, .init(when: .lands, inSubfolders: false, subfolders: .named), "named is what Lands watches anyway")
    let off = folder(.everything, .none).choice.choosing(.lands)
    XCTAssertEqual(off, .init(when: .lands, inSubfolders: false, subfolders: .named))
    let back = folder(.placed, .named).choice.choosing(.anything)
    XCTAssertEqual(back, .init(when: .anything, inSubfolders: false, subfolders: .none))
  }

  /// With no subfolder watched a file put into Trip_800px is not heard: the
  /// line under it says so, and does not promise it.
  func test_theHint_promisesOnlyWhatIsHeard() {
    WordMark.current = "_"
    let off = folder(.renamedOrPlaced, .none).choice
    XCTAssertFalse(off.hint.contains("or put it into"), off.hint)
    XCTAssertTrue(off.hint.contains("In subfolders too"), off.hint)
    let on = folder(.renamedOrPlaced, .named).choice
    XCTAssertTrue(on.hint.contains("or put it into Trip_800px"), on.hint)
  }

  func test_onlyWhereANameOrAnythingAsks_isThereAChoiceOfWhichSubfolders() {
    XCTAssertTrue(When.anything.choosesWhichSubfolders)
    XCTAssertTrue(When.renamed.choosesWhichSubfolders)
    XCTAssertFalse(When.lands.choosesWhichSubfolders)
  }

  // MARK: - Goes to

  func test_nextToTheOriginal_isTheFolderItself() {
    var copies = MonitoredFolder(url: root, ruleId: UUID(), destinationMode: .copyTo, destinationURL: root)
    XCTAssertNil(copies.shownDestination)
    copies = copies.going(to: nil)
    XCTAssertEqual(copies.destinationURL?.path, root.path, "a preset's copies need somewhere to go")
    let names = MonitoredFolder(url: root, ruleId: AppModel.noPreset, destinationMode: .copyTo, destinationURL: nil)
    XCTAssertNil(names.going(to: nil).destinationURL, "a folder that does what names say writes beside the file")
    let other = URL(fileURLWithPath: "/tmp/out")
    XCTAssertEqual(copies.going(to: other).shownDestination?.path, other.path)
  }

  /// Desktop and Downloads, watched while backups were on, replace the
  /// original. Given a preset, they copy into the folder itself: a preset never
  /// inherits the names folder's way, which kept no original.
  func test_aNamesFolderGivenAPreset_copiesIntoItself() {
    let names = MonitoredFolder(url: root, ruleId: AppModel.noPreset, destinationMode: .overwrite, destinationURL: nil)
    for backsUp in [true, false] {
      let made = names.making(UUID(), backsUp: backsUp)
      XCTAssertEqual(made.destinationMode, .copyTo, "backups \(backsUp)")
      XCTAssertEqual(made.destinationURL?.path, root.path, "backups \(backsUp)")
    }
  }

  func test_anotherPreset_neverKeepsReplacing_withoutBackups() {
    let replacing = MonitoredFolder(url: root, ruleId: UUID(), destinationMode: .overwrite, destinationURL: nil)
    XCTAssertEqual(replacing.making(UUID(), backsUp: true).destinationMode, .overwrite, "the original is kept in Backups")
    let unsafe = replacing.making(UUID(), backsUp: false)
    XCTAssertEqual(unsafe.destinationMode, .copyTo)
    XCTAssertEqual(unsafe.destinationURL?.path, root.path)
  }

  func test_anotherPreset_keepsWhereItWent() {
    let out = URL(fileURLWithPath: "/tmp/out")
    let moving = MonitoredFolder(url: root, ruleId: UUID(), destinationMode: .moveTo, destinationURL: out)
    let made = moving.making(UUID(), backsUp: false)
    XCTAssertEqual(made.destinationMode, .moveTo)
    XCTAssertEqual(made.destinationURL?.path, out.path)
    let lacking = MonitoredFolder(url: root, ruleId: UUID(), destinationMode: .copyTo, destinationURL: nil)
    XCTAssertEqual(lacking.making(UUID(), backsUp: true).destinationURL?.path, root.path, "copies need somewhere to go")
  }

  // MARK: - The line in the list

  func test_theLineInTheList() {
    WordMark.current = "_"
    let beside = folder(.renamedOrPlaced, .none)
    XCTAssertEqual(beside.summary(presetName: nil), "Renamed → as its name says → next to it")
    var replacing = folder(.everything, .none, preset: UUID())
    replacing.destinationMode = .overwrite
    XCTAssertEqual(replacing.summary(presetName: "Compress"), "Anything arrives → Compress → in its place")
    var moving = folder(.placed, .named, preset: UUID())
    moving.destinationMode = .moveTo
    moving.destinationURL = URL(fileURLWithPath: "/tmp/Instagram")
    XCTAssertEqual(moving.summary(presetName: "Square"), "Lands in a subfolder that asks → Square → moved into Instagram")
  }

  /// A folder that does what names say was never asked where: it replaces
  /// where Backups keeps the original and writes beside it where not,
  /// whatever it was stored with.
  func test_aNamesFolder_saysWhatBackupsMakeIt() {
    WordMark.current = "_"
    var stored = folder(.renamed, .none)
    stored.destinationMode = .overwrite
    XCTAssertEqual(stored.asItWorks(backsUp: false).summary(presetName: nil), "Renamed → as its name says → next to it")
    XCTAssertEqual(stored.asItWorks(backsUp: false).example(for: "a.png", preset: nil).result, "800 px wide, next to it")
    stored.destinationMode = .copyTo
    XCTAssertEqual(stored.asItWorks(backsUp: true).summary(presetName: nil), "Renamed → as its name says → in its place")
    var preset = folder(.renamed, .none, preset: UUID())
    preset.destinationMode = .moveTo
    preset.destinationURL = URL(fileURLWithPath: "/tmp/out")
    XCTAssertEqual(preset.asItWorks(backsUp: true), preset, "a preset's folder goes where it was told")
  }

  // MARK: - For example

  func test_theExample_isWorkedOutFromTheSettings() {
    WordMark.current = "_"
    let names = folder(.renamed, .none)
    let example = names.example(for: "holiday.png", preset: nil)
    XCTAssertEqual(example.name, "holiday_800px.png")
    XCTAssertEqual(example.result, "800 px wide, next to it")

    let lands = folder(.placed, .named)
    XCTAssertEqual(lands.example(for: "holiday.png", preset: nil).name, "Trip_800px/holiday.png")

    var anything = folder(.everything, .none)
    anything.destinationMode = .overwrite
    let jpeg = RulePreset(name: "Web", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    let made = anything.example(for: "holiday.png", preset: jpeg)
    XCTAssertEqual(made.name, "holiday.png")
    XCTAssertEqual(made.result, "JPEG, in its place")
  }

  /// A word in the name that changes what the preset does is said to be
  /// the name's doing: the preset alone would not make that.
  func test_aWordThatChangesThePreset_isSaidToBeTheNames() {
    WordMark.current = "_"
    let jpeg = RulePreset(name: "Web", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    let renamed = folder(.renamed, .none, preset: jpeg.id)
    XCTAssertEqual(renamed.example(for: "a.png", preset: jpeg).result, "JPEG · 800 px wide, because the name asks, next to it")
    var asked = jpeg
    asked.nameTrigger = "web"
    XCTAssertEqual(renamed.example(for: "a.png", preset: asked).result, "JPEG, next to it", "its own word asks for nothing else")
  }

  /// The example is a file the rule above it would take, and one Forge did
  /// not make; where there is none, a made-up one it would take.
  func test_theExampleFile_isOneTheRuleTakes() throws {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: place) }
    let write = { (name: String, age: TimeInterval) throws -> URL in
      let url = place.appendingPathComponent(name)
      try Data("x".utf8).write(to: url)
      try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
      return url
    }
    _ = try write("old.png", 300)
    _ = try write("tavola5.jpeg", 10)
    let made = try write("made.png", 5)
    var pngOnly = RulePreset(name: "P", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    pngOnly.inputFormats = ["png"]

    XCTAssertEqual(MonitoredFolder.exampleFile(in: place, preset: pngOnly, made: [made.standardizedFileURL.path]), "old.png")
    XCTAssertEqual(MonitoredFolder.exampleFile(in: place, preset: nil, made: [made.standardizedFileURL.path]), "tavola5.jpeg")
    var heicOnly = pngOnly
    heicOnly.inputFormats = ["heic"]
    XCTAssertEqual(MonitoredFolder.exampleFile(in: place, preset: heicOnly, made: []), "photo.heic", "none there: made up, of a kind it takes")
    let video = RulePreset(name: "V", description: "", category: .video, actions: [])
    XCTAssertEqual(MonitoredFolder.exampleFile(in: place, preset: video, made: []), "clip.mov")
  }

  /// The example is about a file that asks nothing yet: one that already
  /// has words in its name would read them twice.
  func test_aFileWithWordsInItsName_isNotTheExample() {
    WordMark.current = "_"
    XCTAssertTrue(MonitoredFolder.asksNothing("IMG_1234.JPG"))
    XCTAssertTrue(MonitoredFolder.asksNothing("Screenshot 2026-12-08 at 10.00.png"))
    XCTAssertFalse(MonitoredFolder.asksNothing("n_800px_zzz-800.jpeg"))
    XCTAssertFalse(MonitoredFolder.asksNothing("clip_mute.mp4"))
    // What Forge made from one, its own mark after the words.
    XCTAssertFalse(MonitoredFolder.asksNothing("k_800px-800.jpeg"))
  }

  func test_theExample_usesThePresetsOwnWord_andTheSignInForce() {
    WordMark.current = "-"
    var preset = RulePreset(name: "Web", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    preset.nameTrigger = "web"
    XCTAssertEqual(folder(.renamed, .none).example(for: "a.png", preset: preset).name, "a-web.png")
  }
}

/// The pane writes the folder through the app: added as Desktop is, then
/// changed answer by answer.
@MainActor
final class FolderPaneInTheAppTests: BaseTestCase {
  private func model() -> AppModel {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    return model
  }

  func test_addFolder_watchesItForNames_andGivesItBack() throws {
    let model = model(), place = try folder("in")
    let added = try XCTUnwrap(model.watchForNames(place))
    XCTAssertEqual(added.ruleId, AppModel.noPreset)
    XCTAssertEqual(added.converts, .renamedOrPlaced)
    XCTAssertEqual(model.watchForNames(place)?.id, added.id, "added twice, it is the one there")
    XCTAssertEqual(model.folders.count, 1)
  }

  func test_anAnswerThatWouldTakeInAnotherFolder_saysWhy_andChangesNothing() throws {
    let model = model(), place = try folder("in"), inside = try folder("in/Trip")
    let outer = try XCTUnwrap(model.watchForNames(place))
    XCTAssertNotNil(model.watchForNames(inside))
    let wider = outer.with(outer.choice.choosing(.anything).ticking(true))
    let why = try XCTUnwrap(model.whyNot(outer, becoming: wider), "everything in Trip would be converted twice")
    XCTAssertTrue(why.contains("Trip"))
    XCTAssertNil(model.whyNot(outer, becoming: outer.with(outer.choice.choosing(.renamed))), "not watching more is fine")
    model.replaceFolder(outer, with: wider)
    XCTAssertEqual(model.folders.first { $0.id == outer.id }?.subfolders, outer.subfolders, "left as it was")
  }

  func test_anAnswerChanged_isWrittenDown() async throws {
    let model = model(), place = try folder("in")
    let added = try XCTUnwrap(model.watchForNames(place))
    model.replaceFolder(added, with: added.with(added.choice.choosing(.anything).ticking(true)))
    let now = try XCTUnwrap(model.folders.first)
    XCTAssertEqual(now.converts, .everything)
    XCTAssertEqual(now.subfolders, .all)
    // Written down in the background: given a moment.
    var saved: [MonitoredFolder] = []
    for _ in 0..<20 where saved.first?.subfolders != .all {
      try await Task.sleep(nanoseconds: 100_000_000)
      saved = try await store.loadMonitoredFolders()
    }
    XCTAssertEqual(saved.first?.subfolders, .all, "saved")
  }
}
