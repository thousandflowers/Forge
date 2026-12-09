import XCTest
@testable import Forge

/// Bringing back what an Undo took away, in place.
final class RedoTests: BaseTestCase {
  private let png = RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])

  private func convert(_ source: URL, _ mode: DestinationMode, to folder: URL? = nil) async throws -> ProcessingHistory {
    var settings = AppSettings()
    settings.createBackupBeforeOverwrite = true
    return try await coordinator(settings: settings).processFile(
      try ProcessableFile(url: source), with: png, destinationMode: mode, destinationURL: folder
    ) { _ in }
  }

  /// A Trash of the test's own: the real one is somebody's. Each file goes in
  /// a folder of its own, as the Trash keeps two of one name apart.
  private func trash() throws -> Undo.Discard {
    let bin = try folder("Trash")
    return { url in
      let place = bin.appendingPathComponent(UUID().uuidString).appendingPathComponent(url.lastPathComponent)
      try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: url, to: place)
      return place
    }
  }

  /// Undone through a row of History, as the window does it; read back.
  @MainActor
  private func undone(_ entries: [ProcessingHistory], by model: AppModel) async throws -> [ProcessingHistory] {
    await model.undo(entries).value
    let ids = Set(entries.map(\.id))
    return model.history.filter { ids.contains($0.id) }
  }

  @MainActor
  private func model() async throws -> AppModel {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false))
    model.discard = try trash()
    await model.refreshHistory()
    return model
  }

  @MainActor
  func test_aCopyTakenAwayComesBackFromTheTrash() async throws {
    let source = try Fixture.image(at: path("a.png")), before = try Data(contentsOf: source)
    let entry = try await convert(source, .copyTo, to: try folder("out"))
    let output = try XCTUnwrap(entry.outputURL), made = try Data(contentsOf: output)
    let model = try await model()

    let back = try await undone([entry], by: model)
    XCTAssertFalse(exists(output))
    XCTAssertTrue(back.allSatisfy { Redo.isPossible(for: $0) })
    XCTAssertTrue(Recent(back[0]).canRedo)

    let redone = await model.redo(back).value
    XCTAssertEqual(redone, [entry.id])
    XCTAssertEqual(try Data(contentsOf: output), made, "the same file, not made again")
    XCTAssertEqual(try Data(contentsOf: source), before)
    let row = try XCTUnwrap(model.history.first { $0.id == entry.id })
    XCTAssertFalse(row.isUndone, "the row lights up again")
    XCTAssertNil(row.undoneTo)
    XCTAssertTrue(Undo.isPossible(for: row), "and can be undone again")
  }

  /// The original put back from Backups goes again, the way the conversion
  /// sent it; its backup stays where it is.
  @MainActor
  func test_aReplacedOriginalIsReplacedAgain() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let entry = try await convert(source, .overwrite)
    let output = try XCTUnwrap(entry.outputURL), backup = try XCTUnwrap(entry.backupURL)
    let model = try await model()

    let back = try await undone([entry], by: model)
    XCTAssertTrue(exists(source))
    XCTAssertFalse(exists(output))
    XCTAssertEqual(back[0].undoneTo?.restored?.standardizedFileURL, source.standardizedFileURL)

    await model.redo(back).value
    XCTAssertTrue(exists(output))
    XCTAssertFalse(exists(source))
    XCTAssertTrue(exists(backup))
    XCTAssertEqual(contents(of: workspace).filter { $0.hasPrefix("a.") }, [output.lastPathComponent])
  }

  /// Every file of a folder's run comes back with one Redo.
  @MainActor
  func test_everyFileOfARunComesBack() async throws {
    let out = try folder("out")
    var entries: [ProcessingHistory] = []
    for name in ["a", "b", "c"] { entries.append(try await convert(try Fixture.image(at: path("\(name).png")), .copyTo, to: out)) }
    let model = try await model()

    let back = try await undone(entries, by: model)
    let redone = await model.redo(back).value
    XCTAssertEqual(Set(redone), Set(entries.map(\.id)))
    for entry in entries { XCTAssertTrue(exists(try XCTUnwrap(entry.outputURL))) }
    XCTAssertTrue(model.history.allSatisfy { !$0.isUndone })
  }

  /// A Redo that cannot finish leaves the row as Undo left it, to be tried again.
  @MainActor
  func test_aRedoThatFailsHalfway_putsBackWhatItMoved() async throws {
    let out = try folder("out")
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: out)
    let model = try await model()
    let undoneRows = try await undone([entry], by: model)
    let back = try XCTUnwrap(undoneRows.first)
    let record = try XCTUnwrap(back.undoneTo), first = try XCTUnwrap(record.trashed.first)
    // A second thing to bring back, to a place that cannot be made: under a file.
    let wall = path("wall")
    try Data("x".utf8).write(to: wall)
    let stray = try folder("Trash").appendingPathComponent("stray.jpg")
    try Data("y".utf8).write(to: stray)
    var broken = back
    broken.undoneTo = Undone(trashed: record.trashed + [.init(from: wall.appendingPathComponent("in/stray.jpg"), to: stray)], restored: record.restored)

    XCTAssertThrowsError(try Redo.run(broken, discard: try trash()))
    XCTAssertFalse(exists(first.from), "what had come back went where Undo left it")
    XCTAssertTrue(exists(first.to))
    XCTAssertTrue(exists(stray))
    XCTAssertTrue(Redo.isPossible(for: back), "and the row can be done again")
  }

  /// Emptied, the Trash has nothing to give back: only Run again is left.
  @MainActor
  func test_afterTheTrashIsEmptied_thereIsNoRedo() async throws {
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: try folder("out"))
    let model = try await model()
    let back = try await undone([entry], by: model)
    try FileManager.default.removeItem(at: path("Trash"))

    XCTAssertFalse(Redo.isPossible(for: back[0]))
    XCTAssertFalse(Recent(back[0]).canRedo)
    XCTAssertThrowsError(try Redo.run(back[0]))
    let redone = await model.redo(back).value
    XCTAssertEqual(redone, [])
    XCTAssertTrue(model.history.first { $0.id == entry.id }?.isUndone ?? false, "still undone")
  }

  /// Undone before Forge kept where things went: nothing to bring back.
  @MainActor
  func test_anOldUndoneRowHasNoRedo() async throws {
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: try folder("out"))
    try await store.markUndone(entry.id)
    let loaded = try await store.loadHistory()
    let old = try XCTUnwrap(loaded.first { $0.id == entry.id })
    XCTAssertTrue(old.isUndone)
    XCTAssertNil(old.undoneTo)
    XCTAssertFalse(Redo.isPossible(for: old))
  }

  /// Deleted rather than trashed, a file has no place to come back from.
  func test_aDiscardThatSaysNoPlaceLeavesNoRecord() async throws {
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: try folder("out"))
    let outcome = try Undo.run(entry) { try FileManager.default.removeItem(at: $0); return nil }
    XCTAssertNil(outcome.record)
  }

  /// One Redo at a time: a second, while the first brings the files back,
  /// is refused.
  @MainActor
  func test_aRowBeingBroughtBack_isNotRedoneTwice() async throws {
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: try folder("out"))
    let model = try await model()
    let back = try await undone([entry], by: model)

    let first = model.redo(back)
    XCTAssertEqual(model.undoing, [entry.id], "the row says it is being brought back")
    let second = model.redo(back)
    let refused = await second.value, done = await first.value
    XCTAssertEqual(refused, [])
    XCTAssertEqual(done, [entry.id])
    XCTAssertNil(model.lastError, model.lastError ?? "")
    XCTAssertEqual(model.undoing, [])
  }

  /// Written down with the row, and read back by a Forge that came before.
  func test_whereThingsWentIsKeptWithTheRow() async throws {
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: try folder("out"))
    let record = Undone(trashed: [.init(from: path("out/a.jpeg"), to: path("Trash/a.jpeg"))], restored: nil)
    try await store.markUndone(entry.id, record: record)
    let kept = try await store.loadHistory().first { $0.id == entry.id }
    XCTAssertEqual(kept?.undoneTo, record)

    try await store.markRedone([entry.id])
    let redone = try await store.loadHistory().first { $0.id == entry.id }
    XCTAssertNil(redone?.undoneAt)
    XCTAssertNil(redone?.undoneTo)
  }

  func test_anUnreadableRecordIsNoRecord() throws {
    let json = #"{"id":"7144E204-662E-4E7A-A990-3DCEF7916560","fileURL":"file:///tmp/a.png","timestamp":0,"status":"completed","duration":1,"undoneAt":0,"undoneTo":{"trashed":7}}"#
    let entry = try JSONDecoder().decode(ProcessingHistory.self, from: Data(json.utf8))
    XCTAssertTrue(entry.isUndone)
    XCTAssertNil(entry.undoneTo)
  }
}
