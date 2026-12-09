import XCTest
@testable import Forge

/// What somebody does by hand again and again, found in History and nowhere
/// else, and offered once as a preset.
final class HabitsTests: XCTestCase {
  private let photos = URL(fileURLWithPath: "/tmp/Photos", isDirectory: true)
  private let downloads = URL(fileURLWithPath: "/tmp/Downloads", isDirectory: true)
  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private let jpeg800: [Forge.Operation] = [.convertFormat(to: .jpeg), .resize(width: 800, height: nil, fitMode: .proportional)]
  private let webp: [Forge.Operation] = [.convertFormat(to: .gif)]

  /// One conversion, `hoursAgo` before now, each an hour apart so none is converted with another.
  private func entry(
    _ name: String = "a.png", hoursAgo: Double, from folder: URL? = nil, into: URL? = nil, actions: [Forge.Operation]? = nil,
    origin: HistoryOrigin? = .menu, status: ProcessingStatus = .completed
  ) -> ProcessingHistory {
    let source = (folder ?? photos).appendingPathComponent(name)
    let made = (into ?? folder ?? photos).appendingPathComponent(source.deletingPathExtension().lastPathComponent + ".jpeg")
    return ProcessingHistory(
      fileURL: source, timestamp: now.addingTimeInterval(-hoursAgo * 3600), status: status, duration: 1,
      outputURL: status == .completed ? made : nil, destinationFolder: into ?? folder ?? photos, actions: actions ?? jpeg800, origin: origin
    )
  }

  private func times(_ count: Int, startingHoursAgo: Double = 1, _ make: (Double) -> ProcessingHistory) -> [ProcessingHistory] {
    (0..<count).map { make(startingHoursAgo + Double($0)) }
  }

  private func habits(_ history: [ProcessingHistory], presets: [RulePreset] = [], setAside: [[Forge.Operation]] = []) -> [Habit] {
    Habits.of(history, presets: presets, setAside: setAside, now: now)
  }

  // MARK: - What counts

  func test_atTheThreshold_itIsAHabit_justUnder_itIsNot() {
    XCTAssertEqual(Habits.atLeast, 5)
    XCTAssertEqual(habits(times(Habits.atLeast) { entry(hoursAgo: $0) }).map(\.times), [5])
    XCTAssertEqual(habits(times(Habits.atLeast - 1) { entry(hoursAgo: $0) }), [])
  }

  func test_filesConvertedTogether_countOnce() {
    // Five files in one go, each begun as the one before ended.
    let batch = (0..<5).map { index in
      var one = entry("f\(index).png", hoursAgo: 1)
      one.timestamp = now.addingTimeInterval(-3600 + Double(index))
      return one
    }
    XCTAssertEqual(habits(batch), [], "one drop of five files is one time, not five")
  }

  func test_onlyByHand() {
    XCTAssertEqual(habits(times(5) { entry(hoursAgo: $0, origin: .convert) }).count, 1)
    XCTAssertEqual(habits(times(5) { entry(hoursAgo: $0, origin: .folder(photos)) }), [])
    XCTAssertEqual(habits(times(5) { entry(hoursAgo: $0, origin: .automatic(.downloads)) }), [])
    XCTAssertEqual(habits(times(5) { entry(hoursAgo: $0, origin: nil) }), [], "who did it is not known: not guessed")
    let both = times(3) { entry(hoursAgo: $0, origin: .menu) } + times(2, startingHoursAgo: 10) { entry(hoursAgo: $0, origin: .convert) }
    XCTAssertEqual(habits(both).map(\.times), [5], "the menu and Convert are both by hand")
  }

  func test_onlyThisWeek() {
    let days = Double(Habits.days)
    XCTAssertEqual(habits(times(4) { entry(hoursAgo: $0) } + [entry(hoursAgo: days * 24 + 1)]), [])
    XCTAssertEqual(habits(times(4) { entry(hoursAgo: $0) } + [entry(hoursAgo: days * 24 - 1)]).count, 1)
  }

  func test_whatFailedOrWasUndone_doesNotCount() {
    XCTAssertEqual(habits(times(4) { entry(hoursAgo: $0) } + [entry(hoursAgo: 20, status: .failed)]), [])
    var undone = entry(hoursAgo: 20)
    undone.undoneAt = now
    XCTAssertEqual(habits(times(4) { entry(hoursAgo: $0) } + [undone]), [])
  }

  func test_eachChainIsItsOwn_theMostDoneFirst() {
    let history = times(5) { entry(hoursAgo: $0, actions: webp) } + times(7, startingHoursAgo: 10) { entry(hoursAgo: $0) }
    XCTAssertEqual(habits(history).map(\.actions), [jpeg800, webp])
    XCTAssertEqual(habits(history).map(\.times), [7, 5])
  }

  // MARK: - What it is not offered for

  func test_aPresetWithTheSameChain_coversIt() {
    let history = times(5) { entry(hoursAgo: $0) }
    let preset = RulePreset(name: "Web", description: "", category: .image, actions: jpeg800)
    XCTAssertEqual(habits(history, presets: [preset]), [])
    let other = RulePreset(name: "Other", description: "", category: .image, actions: webp)
    XCTAssertEqual(habits(history, presets: [other]).count, 1)
  }

  func test_notNow_setsTheChainAside() {
    let history = times(5) { entry(hoursAgo: $0) } + times(5, startingHoursAgo: 10) { entry(hoursAgo: $0, actions: webp) }
    XCTAssertEqual(habits(history, setAside: [jpeg800]).map(\.actions), [webp])
  }

  func test_itsOwnPreset_coversIt_onceMade() throws {
    let history = times(5) { entry(hoursAgo: $0) }
    let habit = try XCTUnwrap(habits(history).first)
    let made = habit.preset
    XCTAssertEqual(made.name, habit.title)
    XCTAssertEqual(made.actions, jpeg800)
    XCTAssertEqual(made.category, .image)
    XCTAssertEqual(made.inputFormats, ["png"], "PNG → JPEG takes PNGs, as its name says")
    XCTAssertEqual(habits(history, presets: [made]), [])
  }

  // MARK: - What the tile says

  func test_theTitle_isTheChainInWords() throws {
    XCTAssertEqual(try XCTUnwrap(habits(times(5) { entry(hoursAgo: $0) }).first).title, "PNG → JPEG, 800 px wide")
    let mixed = times(3) { entry("a.png", hoursAgo: $0) } + times(2, startingHoursAgo: 10) { entry("b.heic", hoursAgo: $0) }
    XCTAssertEqual(try XCTUnwrap(habits(mixed).first).title, "JPEG, 800 px wide", "from PNG and HEIC: the format is not said")
    XCTAssertNil(try XCTUnwrap(habits(mixed).first).preset.inputFormats)
  }

  /// The line names the folder the Watch button names: where they came
  /// from, and where they went, where they all did.
  func test_theLine_namesTheFoldersOnlyWhereTheyAllCameAndWent() throws {
    let same = try XCTUnwrap(habits(times(5) { entry(hoursAgo: $0) }).first)
    XCTAssertEqual(same.line, "5 times this week, always in Photos, always by hand.")
    let across = try XCTUnwrap(habits(times(5) { entry(hoursAgo: $0, from: downloads, into: photos) }).first)
    XCTAssertEqual(across.line, "5 times this week, from Downloads into Photos, always by hand.")
    let spread = times(3) { entry(hoursAgo: $0) } + times(2, startingHoursAgo: 10) { entry(hoursAgo: $0, into: downloads) }
    XCTAssertEqual(try XCTUnwrap(habits(spread).first).line, "5 times this week, always from Photos, always by hand.")
    let scattered = times(3) { entry(hoursAgo: $0) } + times(2, startingHoursAgo: 10) { entry(hoursAgo: $0, from: downloads, into: photos) }
    XCTAssertEqual(try XCTUnwrap(habits(scattered).first).line, "5 times this week, always into Photos, always by hand.")
  }

  func test_aFolderToWatch_onlyWhereTheyAllCameFromOne() throws {
    XCTAssertEqual(try XCTUnwrap(habits(times(5) { entry(hoursAgo: $0) }).first).from, photos)
    let spread = times(3) { entry(hoursAgo: $0) } + times(2, startingHoursAgo: 10) { entry(hoursAgo: $0, from: downloads) }
    XCTAssertNil(try XCTUnwrap(habits(spread).first).from)
  }

  func test_afterwards_theLineSaysWhereItIsNow() throws {
    let habit = try XCTUnwrap(habits(times(5) { entry(hoursAgo: $0) }).first)
    XCTAssertEqual(
      habit.madeLine(in: ["Convert", "Folders", "the menu over the file"]),
      "Now a preset, “PNG → JPEG, 800 px wide”: it’s in Convert, in Folders and in the menu over the file."
    )
    XCTAssertEqual(habit.madeLine(in: ["Convert"]), "Now a preset, “PNG → JPEG, 800 px wide”: it’s in Convert.")
    XCTAssertEqual(habit.madeLine(in: []), "Now a preset, “PNG → JPEG, 800 px wide”: it’s in Presets.", "switched off, it is still there")
    XCTAssertEqual(habit.watchedLine, "Photos is watched too: a PNG put there becomes this by itself.")
  }
}

/// The tile in History and the strip in a new preset ask the same question,
/// in the same place.
@MainActor
final class HabitsInTheAppTests: BaseTestCase {
  func test_theStrip_andTheTiles_comeFromOneFunction() throws {
    let model = fresh()
    let now = Date()
    let photos = try folder("Photos")
    // Sizes no preset of the first run asks for: those cover their chains.
    let chains: [[Forge.Operation]] = (0..<4).map { [.convertFormat(to: .jpeg), .resize(width: 1201 + $0, height: nil, fitMode: .proportional)] }
    model.history = chains.enumerated().flatMap { index, chain in
      (0..<(5 + index)).map { time in
        ProcessingHistory(
          fileURL: photos.appendingPathComponent("a.heic"), timestamp: now.addingTimeInterval(-Double(index * 10 + time + 1) * 3600),
          status: .completed, duration: 1, outputURL: photos.appendingPathComponent("a.out"), destinationFolder: photos,
          actions: chain, origin: .convert
        )
      }
    }
    let all = Habits.of(model.history, presets: model.presets, setAside: model.settings.habitsSetAside, now: now)
    XCTAssertEqual(all.count, 4)
    XCTAssertEqual(model.habits(now: now), all)
    XCTAssertEqual(HabitStrip.offered(model.habits(now: now)), Array(all.prefix(3)))
    XCTAssertEqual(HabitTiles.offered(model.habits(now: now)), Array(all.prefix(2)))
  }

  /// Worked out once and kept: whatever it depends on changed, it is worked
  /// out again, and never says what was true before.
  func test_kept_untilHistoryPresetsOrWhatWasSetAsideChange() throws {
    let model = fresh()
    let now = Date()
    let photos = try folder("Photos")
    let chain: [Forge.Operation] = [.convertFormat(to: .jpeg), .resize(width: 1301, height: nil, fitMode: .proportional)]
    let entry = { (hour: Int) in
      ProcessingHistory(
        fileURL: photos.appendingPathComponent("a.heic"), timestamp: now.addingTimeInterval(-Double(hour) * 3600),
        status: .completed, duration: 1, outputURL: photos.appendingPathComponent("a.out"), destinationFolder: photos,
        actions: chain, origin: .convert
      )
    }
    model.history = (1...4).map(entry)
    XCTAssertEqual(model.habits(now: now), [], "four times is not yet a habit")
    model.history += [entry(5)]
    XCTAssertEqual(model.habits(now: now).map(\.actions), [chain], "history changed")
    model.settings.habitsSetAside = [chain]
    XCTAssertEqual(model.habits(now: now), [], "set aside")
    model.settings.habitsSetAside = []
    XCTAssertEqual(model.habits(now: now).count, 1)
    model.presets = [RulePreset(name: "x", description: "", category: .image, actions: chain)]
    XCTAssertEqual(model.habits(now: now), [], "kept as a preset")
  }

  /// Settings are the test process's own defaults: what one test set aside
  /// is set back, or the next one would not see its habit.
  private func fresh() -> AppModel {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    model.settings.habitsSetAside = []
    addTeardownBlock { @MainActor in
      model.settings.habitsSetAside = []
      try? model.settings.save()
    }
    return model
  }

  private func habitual(_ model: AppModel, in photos: URL, now: Date) {
    model.history = (0..<5).map { time in
      ProcessingHistory(
        fileURL: photos.appendingPathComponent("a.png"), timestamp: now.addingTimeInterval(-Double(time + 1) * 3600),
        status: .completed, duration: 1, outputURL: photos.appendingPathComponent("a.jpeg"), destinationFolder: photos,
        actions: [.convertFormat(to: .jpeg), .resize(width: 1234, height: nil, fitMode: .proportional)], origin: .menu
      )
    }
  }

  func test_makeItAPreset_keepsItWithoutLeavingHistory() throws {
    let model = fresh()
    let now = Date()
    habitual(model, in: try folder("Photos"), now: now)
    model.section = .history
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let made = model.keep(habit)
    XCTAssertEqual(model.presets.last?.id, made.id)
    XCTAssertEqual(made.actions, habit.actions)
    XCTAssertEqual(model.section, .history, "the tile says it is done, where it was clicked")
    XCTAssertEqual(model.habits(now: now), [], "a preset now covers it")
  }

  func test_watchTheFolder_withThatPreset() throws {
    let model = fresh()
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let watched = try XCTUnwrap(model.watch(habit))
    XCTAssertEqual(watched.url.standardizedFileURL.path, photos.standardizedFileURL.path)
    let preset = try XCTUnwrap(model.presets.first { $0.id == watched.ruleId })
    XCTAssertEqual(preset.actions, habit.actions, "watched for the same chain, as a preset")
    XCTAssertEqual(model.folders.count, 1)
  }

  func test_watchAlone_makesAPreset_forWhatWasDoneOnly() throws {
    let model = fresh()
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let before = model.presets.count
    let watched = try XCTUnwrap(model.watch(habit))
    let preset = try XCTUnwrap(model.presets.first { $0.id == watched.ruleId })
    XCTAssertEqual(model.presets.count, before + 1)
    XCTAssertEqual(preset.inputFormats, ["png"], "what was done to PNGs, for PNGs")
    XCTAssertTrue(preset.accepts(photos.appendingPathComponent("b.png")))
    XCTAssertFalse(preset.accepts(photos.appendingPathComponent("b.heic")))
  }

  /// Converted beside the originals, the habit is watched so: a copy into the
  /// folder itself, never a watch Folders calls broken, nor a run again that
  /// would replace the originals.
  func test_watch_whereTheCopiesStayedBeside_copiesIntoTheFolder() throws {
    let model = fresh()
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let watched = try XCTUnwrap(model.watch(habit))
    XCTAssertEqual(watched.destinationMode, .copyTo)
    XCTAssertEqual(watched.destinationURL?.standardizedFileURL.path, photos.standardizedFileURL.path)
    XCTAssertFalse(watched.lacksDestination)
    XCTAssertNil(model.trouble(with: watched))

    // What the folder records as it converts, run again.
    let arrived = photos.appendingPathComponent("b.png")
    XCTAssertTrue(FileManager.default.createFile(atPath: arrived.path, contents: Data([1])))
    model.rerun(ProcessingHistory(
      fileURL: arrived, timestamp: now, status: .completed, duration: 1, outputURL: photos.appendingPathComponent("b.jpeg"),
      destinationFolder: watched.destinationURL, actions: habit.actions, origin: .folder(photos)
    ))
    XCTAssertEqual(model.pending?.mode, .copyTo, "a copy again, never the originals replaced")
  }

  /// A folder that cannot be watched is said on the tile, before anything is
  /// made: no preset is left behind for a watch that never began.
  func test_watch_whereTheFolderIsWatchedAlready_makesNothing_andSaysWhy() throws {
    let model = fresh()
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let now = Date(), photos = try folder("Photos")
    let trip = photos.appendingPathComponent("Trip", isDirectory: true)
    try FileManager.default.createDirectory(at: trip, withIntermediateDirectories: true)
    model.addFolder(url: photos, presetID: AppModel.noPreset, mode: .copyTo, destination: nil, subfolders: .all)
    XCTAssertEqual(model.folders.count, 1)
    habitual(model, in: trip, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let before = model.presets.count

    let why = try XCTUnwrap(model.whyNotWatch(habit))
    XCTAssertTrue(why.contains("Photos"), why)
    let refusal = try XCTUnwrap(model.refusal(habit))
    XCTAssertEqual(refusal.button, "Already covered by Photos")
    XCTAssertEqual(refusal.why, "“Trip” is inside “Photos”, which watches its subfolders. Everything in it would be converted twice.")
    XCTAssertNil(model.watch(habit))
    XCTAssertEqual(model.presets.count, before, "no preset for a watch that never began")
    XCTAssertEqual(model.folders.count, 1)
  }

  func test_watchAfterMakeItAPreset_reusesThatPreset() throws {
    let model = fresh()
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let made = model.keep(habit)
    let before = model.presets.count
    let watched = try XCTUnwrap(model.watch(habit))
    XCTAssertEqual(watched.ruleId, made.id, "the preset the tile made")
    XCTAssertEqual(model.presets.count, before, "and no second one")
  }

  func test_theStrip_startsAPreset_forWhatWasDoneOnly() throws {
    let model = fresh()
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    // What the editor is filled with, and what it saves of it.
    let state = PresetEditorView.start(habit.preset, nil)
    XCTAssertEqual(state.category, .image)
    XCTAssertEqual(state.category.keeps(state.inputFormats), ["png"])
    var saved = habit.preset
    saved.inputFormats = state.category.keeps(state.inputFormats)
    XCTAssertTrue(saved.accepts(photos.appendingPathComponent("b.png")))
    XCTAssertFalse(saved.accepts(photos.appendingPathComponent("b.heic")))
  }

  func test_madeAPreset_saysEveryPlaceItIsOffered() throws {
    let model = fresh()
    let now = Date(), photos = try folder("Photos")
    habitual(model, in: photos, now: now)
    try Fixture.image(at: photos.appendingPathComponent("a.png"))
    model.settings.menuPresets = []
    let habit = try XCTUnwrap(model.habits(now: now).first)
    let preset = model.keep(habit)
    XCTAssertEqual(model.places(offering: preset, for: habit.sample), ["Convert", "Folders"], "the menu over the file is off")
    model.lendDragMenu(true)
    defer { model.lendDragMenu(false) }
    XCTAssertEqual(model.places(offering: preset, for: habit.sample), ["Convert", "Folders", "the menu over the file"])
    model.settings.menuPresets = [UUID()]
    XCTAssertEqual(model.places(offering: preset, for: habit.sample), ["Convert", "Folders"], "a menu of chosen presets, not this one")
  }

  func test_notNow_isKeptInSettings() throws {
    let model = fresh()
    let now = Date()
    habitual(model, in: try folder("Photos"), now: now)
    let habit = try XCTUnwrap(model.habits(now: now).first)
    model.setAside(habit)
    XCTAssertEqual(model.settings.habitsSetAside, [habit.actions])
    XCTAssertEqual(model.habits(now: now), [])
  }
}

final class HabitsSetAsideSettingTests: XCTestCase {
  func test_setAside_isWrittenAndRead_andAbsentIsNone() throws {
    var settings = AppSettings()
    XCTAssertEqual(settings.habitsSetAside, [])
    settings.habitsSetAside = [[.convertFormat(to: .jpeg)]]
    let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(read.habitsSetAside, [[.convertFormat(to: .jpeg)]])
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).habitsSetAside, [])
    let unreadable = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"habitsSetAside":[[{"nothing":1}]],"defaultQuality":55}"#.utf8))
    XCTAssertEqual(unreadable.habitsSetAside, [], "a chain from another version is not worth the other settings")
    XCTAssertEqual(unreadable.defaultQuality, 55)
  }
}

/// The formats a preset takes, as the editor saves them: only those of its kind.
final class PresetCategoryKeepsTests: XCTestCase {
  func test_aKindKeepsItsOwnFormats_andNoOthers() {
    XCTAssertEqual(PresetCategory.image.keeps(["png"]), ["png"])
    XCTAssertEqual(PresetCategory.image.keeps(["png", "mp4"]), ["png"])
    XCTAssertNil(PresetCategory.video.keeps(["png"]), "made Video, the PNG it took is gone")
    XCTAssertEqual(PresetCategory.custom.keeps(["png", "mp4"]), ["mp4", "png"], "a custom one takes what was chosen")
    XCTAssertNil(PresetCategory.image.keeps([]))
  }
}

/// Opened and saved untouched, a preset takes what it took: a ready one's
/// formats are its own, in its order, whatever its kind would keep.
@MainActor
final class EditorKeepsInputFormatsTests: XCTestCase {
  func test_aReadyPreset_savedUntouched_takesTheSameFormats_andIsNotChanged() throws {
    let limited = ReadyTools.entries.map(\.preset).filter { $0.inputFormats != nil }
    XCTAssertTrue(limited.contains { $0.inputFormats == ["json", "xml", "css", "js", "svg"] }, "Tidy is among them")
    for preset in limited {
      let editor = PresetEditorView(preset: preset, onSave: { _ in }, onClose: {})
      XCTAssertEqual(editor.draft().inputFormats, preset.inputFormats, preset.name)
      XCTAssertFalse(editor.isDirty, "\(preset.name): nothing was changed")
    }
  }

  func test_anotherKind_keepsOnlyItsOwnFormats() {
    var habit = RulePreset(name: "PNGs", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])
    habit.inputFormats = ["png"]
    XCTAssertEqual(PresetEditorView.inputFormats(["png"], category: .image, existing: habit), ["png"])
    XCTAssertNil(PresetEditorView.inputFormats(["png"], category: .video, existing: habit), "made Video, the PNG it took is gone")
    XCTAssertEqual(PresetEditorView.inputFormats(["png", "mp4"], category: .image, existing: nil), ["png"], "a new one, by its kind")
  }
}

/// A tile acted on stays while History is open. The habit it was about is
/// worked out again at every change, its count and sample with it: the same
/// habit by what it does, never a second tile for it.
final class HabitsActedOnTests: XCTestCase {
  private func habit(_ actions: [Forge.Operation], times: Int) -> Habit {
    Habit(actions: actions, times: times, title: "t", into: nil, from: nil, format: nil, extensions: nil,
          category: .image, sample: URL(fileURLWithPath: "/tmp/a.png"))
  }

  func test_aHabitCountedAgain_isTheSameTile() {
    let jpeg: [Forge.Operation] = [.convertFormat(to: .jpeg)], png: [Forge.Operation] = [.convertFormat(to: .png)]
    var acted = HabitsActedOn()
    acted.hold(habit(jpeg, times: 3))
    acted.hold(habit(jpeg, times: 4))
    XCTAssertEqual(acted.kept.map(\.times), [3], "held once")
    let shown = acted.shown(offered: [habit(jpeg, times: 5), habit(png, times: 2)], most: 2)
    XCTAssertEqual(shown.map(\.actions), [jpeg, png])
    acted.letGo(habit(jpeg, times: 9))
    XCTAssertEqual(acted.kept, [])
  }
}

/// Started from a habit, the editor names the preset after it, unless a name
/// was typed already: that is somebody's, and stays.
@MainActor
final class EditorStartsFromAHabitTests: XCTestCase {
  func test_aTypedName_staysWhenAHabitIsTaken() {
    XCTAssertEqual(PresetEditorView.name(typed: "", habit: "PNG → JPEG"), "PNG → JPEG")
    XCTAssertEqual(PresetEditorView.name(typed: "  ", habit: "PNG → JPEG"), "PNG → JPEG")
    XCTAssertEqual(PresetEditorView.name(typed: "For the web", habit: "PNG → JPEG"), "For the web")
  }
}
