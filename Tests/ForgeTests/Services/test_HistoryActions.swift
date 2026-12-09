import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// A past run, made into something that can be run again.
///
/// A history entry and a preset are the same thing said twice - a name and a
/// list of actions - so most of this is about that mapping being a rename
/// rather than a translation, and about what happens when the file a row
/// describes is no longer there.
@MainActor
final class HistoryActionTests: BaseTestCase {

  // MARK: - The mapping

  func test_savedPreset_carriesTheWholeChain() throws {
    let entry = Self.entry(actions: [
      .convertFormat(to: .jpeg),
      .resize(width: 1080, height: 1080, fitMode: .cropCenter),
      .quality(level: 82),
      .filter(type: .sepia),
      .limitSize(bytes: 2_000_000),
    ])

    let preset = try XCTUnwrap(entry.savedPreset)

    XCTAssertEqual(preset.actions, entry.actions, "the chain is what happened; it goes across unchanged")
    XCTAssertEqual(preset.category, .image, "filed by what was converted, so it is offered for that again")
    XCTAssertTrue(preset.name.contains("Web JPEG"), "named after the run it came from")
    XCTAssertTrue(preset.doesSomething)
  }

  /// The whole point of saving one: it has to be a preset like any other.
  func test_savedPreset_isSavedThroughTheOrdinaryPath() async throws {
    let model = AppModel(persistence: store)
    let entry = Self.entry(actions: [.convertFormat(to: .png), .quality(level: 70)])

    model.savePreset(from: entry)

    let saved = try XCTUnwrap(model.presets.first)
    XCTAssertEqual(saved.actions, entry.actions)

    // Give the write a turn to land, then read it back off disk.
    try await Task.sleep(nanoseconds: 300_000_000)
    let onDisk = try await store.loadAllPresets()
    XCTAssertEqual(onDisk.map(\.name), [saved.name])
  }

  /// A batch set up by hand has no name of its own, so it is named for what it
  /// does - not for the one file it happened to run on.
  func test_savePreset_namesAOneOffForWhatItDoes() throws {
    let model = AppModel(persistence: store)

    model.savePreset(from: Self.entry(actions: [
      .convertFormat(to: .jpeg),
      .resize(width: 400, height: 300, fitMode: .proportional),
      .quality(level: 70),
    ]))
    XCTAssertEqual(model.presets.first?.name, "PNG → JPEG, up to 400 × 300 px", "quality is said in the editor alone")
  }

  func test_describedName_readsWellWithoutAFormatOrWithSeveral() {
    let photo = URL(fileURLWithPath: "/tmp/photo.JPG")
    XCTAssertEqual(ProcessingHistory.describedName(for: photo, actions: [.quality(level: 70)]), "JPEG")
    XCTAssertEqual(
      ProcessingHistory.describedName(for: photo, actions: [.convertFormat(to: .png), .convertFormat(to: .tiff)]),
      "JPEG → PNG + TIFF"
    )
    // No extension to read a kind from: what it becomes is still worth saying.
    XCTAssertEqual(
      ProcessingHistory.describedName(for: URL(fileURLWithPath: "/tmp/photo"), actions: [.convertFormat(to: .png)]),
      "→ PNG"
    )
    XCTAssertEqual(
      ProcessingHistory.describedName(for: URL(fileURLWithPath: "/tmp/photo"), actions: [.quality(level: 70)]),
      "Untitled"
    )
    XCTAssertEqual(PresetChip.said([.convertFormat(to: .webP), .resize(width: 800, height: nil, fitMode: .proportional), .quality(level: 85)]), ["WebP", "800 px wide"])
  }

  /// History written before the chain was recorded describes a conversion it
  /// cannot reproduce, and says so rather than offering a preset that does
  /// nothing.
  func test_anOldEntry_cannotBeSavedOrRepeated() {
    let model = AppModel(persistence: store)
    let entry = Self.entry(actions: nil)

    XCTAssertFalse(entry.isRepeatable)
    XCTAssertNil(entry.savedPreset)
    XCTAssertNil(entry.rerunPreset)

    model.savePreset(from: entry)
    XCTAssertTrue(model.presets.isEmpty)
    XCTAssertNotNil(model.lastError, "and it says why, rather than doing nothing in silence")
  }

  // MARK: - Running it again

  func test_rerun_putsTheSameChainOnTheConvertScreen() throws {
    let source = try Fixture.image(at: path("holiday.png"))
    let destination = try folder("out")
    let model = AppModel(persistence: store)
    let entry = Self.entry(
      file: source,
      actions: [.convertFormat(to: .jpeg), .quality(level: 70)],
      destination: destination
    )

    model.rerun(entry)

    let pending = try XCTUnwrap(model.pending)
    XCTAssertEqual(pending.files, [source])
    XCTAssertEqual(pending.preset.actions, entry.actions)
    XCTAssertEqual(pending.destination, destination)
    XCTAssertEqual(pending.mode, .copyTo, "a copy is repeated as a copy, never as a move")
    XCTAssertNil(model.lastError)
  }

  /// The delicate one. A file that has been renamed, moved, or replaced in
  /// place by this very conversion is named out loud, and whatever is still
  /// there goes ahead.
  func test_rerun_saysWhichFilesAreGoneAndCarriesOn() throws {
    let here = try Fixture.image(at: path("still-here.png"))
    let gone = path("moved-away.png")

    let split = AppModel.split([here, gone])
    XCTAssertEqual(split.here, [here])
    XCTAssertEqual(split.missing, [gone])

    let said = try XCTUnwrap(AppModel.describeMissing(split.missing))
    XCTAssertTrue(said.contains("moved-away.png"), "named, not counted: “1 file was skipped” is not actionable")

    let model = AppModel(persistence: store)
    model.rerun(Self.entry(file: gone, actions: [.convertFormat(to: .jpeg)]))

    XCTAssertNil(model.pending, "nothing left to run")
    XCTAssertNotNil(model.lastError)
    XCTAssertTrue(try XCTUnwrap(model.lastError).contains("moved-away.png"))
  }

  /// A run recorded with no destination folder replaced its original, so doing
  /// it again replaces again - and that is the existing confirmation, reached
  /// through the ordinary gate rather than around it.
  func test_rerunInPlace_stillGoesThroughTheReplaceConfirmation() throws {
    let source = try Fixture.image(at: path("holiday.png"))
    let model = AppModel(persistence: store)

    model.rerun(Self.entry(file: source, actions: [.convertFormat(to: .jpeg)], destination: nil))

    let pending = try XCTUnwrap(model.pending)
    XCTAssertEqual(pending.mode, .overwrite)

    let plan = ConversionPlan(
      file: try ProcessableFile(url: source),
      preset: pending.preset,
      destinationMode: pending.mode
    )
    XCTAssertEqual(plan.confirmationLevel, .block, "replacing the original is asked about, every time")
  }

  /// Files chosen now cannot be stale, so there is nothing to warn about.
  func test_reapply_runsTheSameChainOnFilesChosenNow() throws {
    let first = try Fixture.image(at: path("one.png"))
    let second = try Fixture.image(at: path("two.png"))
    let model = AppModel(persistence: store)
    let entry = Self.entry(actions: [.convertFormat(to: .jpeg), .quality(level: 60)])

    model.reapply(entry, to: [first, second])

    let pending = try XCTUnwrap(model.pending)
    XCTAssertEqual(pending.files, [first, second])
    XCTAssertEqual(pending.preset.actions, entry.actions)
    XCTAssertEqual(pending.mode, .copyTo)
    XCTAssertNil(model.lastError)
  }

  // MARK: - Fixtures

  // MARK: - A folder

  /// A file converted as part of a dropped folder runs the folder again, as
  /// it is now and with the preset it was dropped on, through the same summary.
  func test_aFoldersRunIsTheFolderAgain() async throws {
    let model = AppModel(persistence: store)
    let web = RulePreset(name: "Web", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    model.presets = [web]
    let root = try folder("shoot_privacy")
    var entry = Self.entry(file: root.appendingPathComponent("a.png"), actions: [.convertFormat(to: .jpeg)])
    entry.folder = FolderRun(root: root, presetId: web.id)

    model.rerunFolder(entry)
    XCTAssertEqual(model.droppedFolders.map(\.root), [root])
    XCTAssertEqual(model.droppedFolders.first?.preset?.id, web.id)

    entry.folder = FolderRun(root: path("gone"), presetId: nil)
    model.rerunFolder(entry)
    XCTAssertEqual(model.droppedFolders.count, 1, "a folder no longer there is said, not planned")
    XCTAssertNotNil(model.lastError)
  }

  /// History's pill and its menu run a row again the one way: a dropped
  /// folder as the folder, its tree kept; files as the same files.
  func test_runAgain_aFolderAsTheFolder_filesAsTheFiles() throws {
    let model = AppModel(persistence: store)
    let root = try folder("shoot")
    let inside = try Fixture.image(at: root.appendingPathComponent("a.png"))
    var dropped = Self.entry(file: inside, actions: [.convertFormat(to: .jpeg)])
    dropped.folder = FolderRun(root: root, presetId: nil)
    XCTAssertTrue(HistoryRun(entries: [dropped]).canRunAgain)

    model.runAgain([dropped])
    XCTAssertEqual(model.droppedFolders.map(\.root), [root], "the folder again, subfolders and all")
    XCTAssertNil(model.pending, "never flattened into a list of files")

    let loose = Self.entry(file: try Fixture.image(at: path("b.png")), actions: [.convertFormat(to: .jpeg)])
    model.runAgain([loose])
    XCTAssertEqual(model.pending?.files, [loose.fileURL])
    XCTAssertEqual(model.droppedFolders.count, 1)
  }

  /// History's days and rows are worked out once for each history, not at
  /// every look at the window, and again as soon as it changes.
  func test_historyByDay_followsHistory() {
    let model = AppModel(persistence: store)
    let first = Self.entry(file: path("a.png"), actions: [.convertFormat(to: .jpeg)])
    var later = Self.entry(file: path("b.png"), actions: [.convertFormat(to: .jpeg)])
    later.timestamp = first.timestamp.addingTimeInterval(60)
    model.history = [first]
    XCTAssertEqual(model.historyDays.flatMap(\.runs).map(\.id), [first.id])
    model.history = [later, first]
    XCTAssertEqual(model.historyDays.flatMap(\.runs).map(\.id), [later.id, first.id])
  }

  /// Read again with nothing new in it, History is not set again: every row
  /// and day would be drawn again for nothing.
  func test_historyReadAgainUnchanged_isNotSetAgain() async throws {
    let model = AppModel(persistence: store)
    try await store.appendHistory(Self.entry(file: path("a.png"), actions: [.convertFormat(to: .jpeg)]))
    var sets = 0
    let watching = model.$history.dropFirst().sink { _ in sets += 1 }
    defer { watching.cancel() }
    await model.refreshHistory()
    XCTAssertEqual(sets, 1)
    await model.refreshHistory()
    XCTAssertEqual(sets, 1, "nothing changed")
    try await store.appendHistory(Self.entry(file: path("b.png"), actions: [.convertFormat(to: .jpeg)]))
    await model.refreshHistory()
    XCTAssertEqual(sets, 2)
    XCTAssertEqual(model.history.count, 2)
  }

  /// A row's picture is a file that is there: what was made, else the
  /// original, else none, and no square is drawn for it.
  func test_aRowsPicture_isAFileThatIsThere() throws {
    let source = try Fixture.image(at: path("c.png")), made = try Fixture.image(at: path("c.jpeg"))
    var entry = Self.entry(file: source, actions: [.convertFormat(to: .jpeg)])
    entry.outputURL = made
    XCTAssertEqual(Recent(entry).picture, made)
    try FileManager.default.removeItem(at: made)
    XCTAssertEqual(Recent(entry).picture, source)
    try FileManager.default.removeItem(at: source)
    XCTAssertNil(Recent(entry).picture)
  }

  func test_aFolderDroppedIsPlannedAndTheFilesBesideItAreNot() throws {
    let model = AppModel(persistence: store)
    let root = try folder("shoot")
    let file = path("loose.png")
    try Fixture.image(at: file, width: 32, height: 32)
    XCTAssertEqual(model.takeFolders(from: [root, file]), [file])
    XCTAssertEqual(model.droppedFolders.map(\.root), [root])
  }

  private static func entry(
    file: URL = URL(fileURLWithPath: "/tmp/holiday.png"),
    actions: [Forge.Operation]?,
    destination: URL? = nil
  ) -> ProcessingHistory {
    ProcessingHistory(
      fileURL: file,
      ruleId: UUID(),
      status: .completed,
      duration: 0.2,
      outputURL: destination?.appendingPathComponent("holiday.jpeg"),
      destinationFolder: destination,
      actions: actions,
      presetName: "Web JPEG"
    )
  }
}
