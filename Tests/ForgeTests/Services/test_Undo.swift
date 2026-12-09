import ImageIO
import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// Putting things back the way they were.
final class UndoTests: BaseTestCase {
  private let png = RulePreset(name: "t", description: "", category: .image, actions: [.convertFormat(to: .jpeg)])

  private func convert(_ source: URL, _ mode: DestinationMode, to folder: URL? = nil, preset: RulePreset? = nil, backups: Bool = true) async throws -> ProcessingHistory {
    var settings = AppSettings()
    settings.createBackupBeforeOverwrite = backups
    return try await coordinator(settings: settings).processFile(
      try ProcessableFile(url: source), with: preset ?? png, destinationMode: mode, destinationURL: folder
    ) { _ in }
  }

  /// Deleted rather than put in the Trash: these are test files, and the Trash
  /// is somebody's.
  @discardableResult
  private func undo(_ entry: ProcessingHistory) throws -> URL? {
    try Undo.run(entry) { try FileManager.default.removeItem(at: $0); return nil }.restored
  }

  func test_aCopyIsTakenAwayAndTheOriginalIsNotTouched() async throws {
    let source = try Fixture.image(at: path("a.png")), before = try Data(contentsOf: source)
    let entry = try await convert(source, .copyTo, to: try folder("out"))
    XCTAssertTrue(Undo.isPossible(for: entry))
    try undo(entry)
    XCTAssertFalse(exists(try XCTUnwrap(entry.outputURL)))
    XCTAssertEqual(try Data(contentsOf: source), before)
  }

  func test_aReplacedOriginalComesBack() async throws {
    let source = try Fixture.image(at: path("a.png")), before = try Data(contentsOf: source)
    let entry = try await convert(source, .overwrite)
    XCTAssertFalse(exists(source))
    try undo(entry)
    XCTAssertEqual(try Data(contentsOf: source), before)
    XCTAssertEqual(contents(of: workspace).filter { $0.hasPrefix("a.") }, ["a.png"])
  }

  /// The output has the original's own name: it is the file being put back.
  func test_anOriginalReplacedUnderItsOwnNameComesBack() async throws {
    let source = try Fixture.image(at: path("a.png"), width: 400, height: 300), before = try Data(contentsOf: source)
    let small = RulePreset(name: "t", description: "", category: .image, actions: [.resize(width: 100, height: nil, fitMode: .proportional)])
    let entry = try await convert(source, .overwrite, preset: small)
    XCTAssertNotEqual(try Data(contentsOf: source), before)
    try undo(entry)
    XCTAssertEqual(try Data(contentsOf: source), before)
  }

  /// In a watched folder an original put back looks like a file arriving, and
  /// its name still asks for what was undone.
  @MainActor
  func test_aWatchedFolderDoesNotTakeWhatWasPutBack() async throws {
    let source = try Fixture.image(at: path("a_2MB.png"))
    let model = AppModel(persistence: store)
    model.undo(try await convert(source, .overwrite)) { try FileManager.default.removeItem(at: $0); return nil }
    XCTAssertTrue(exists(source))
    XCTAssertTrue(model.wroteThis(source))
  }

  /// Undo on a row of many: put back away from the main thread, the row
  /// saying so meanwhile. What cannot be put back is said, and the rest go.
  @MainActor
  func test_undoingARow_putsItsFilesBack_awayFromTheWindow() async throws {
    let out = try folder("out")
    var entries: [ProcessingHistory] = []
    for name in ["a", "b", "c"] { entries.append(try await convert(try Fixture.image(at: path("\(name).png")), .copyTo, to: out)) }
    try FileManager.default.removeItem(at: try XCTUnwrap(entries[1].outputURL))
    let model = AppModel(persistence: store, results: ResultCenter(shows: false))
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    await model.refreshHistory()

    let undoing = model.undo(entries)
    XCTAssertEqual(model.undoing, Set(entries.map(\.id)), "the row says it is being put back")
    await undoing.value

    XCTAssertEqual(model.undoing, [])
    XCTAssertFalse(exists(try XCTUnwrap(entries[0].outputURL)))
    XCTAssertFalse(exists(try XCTUnwrap(entries[2].outputURL)))
    let undone = Set(model.history.filter(\.isUndone).map(\.id))
    XCTAssertEqual(undone, [entries[0].id, entries[2].id])
    XCTAssertTrue(model.lastError?.contains("b.png") ?? false, model.lastError ?? "nothing said")
  }

  /// While a row's Undo puts a file back, the file's own undo waits: two at
  /// once would trash what the first just put back.
  @MainActor
  func test_aFileItsRowIsPuttingBack_isNotUndoneAgain() async throws {
    let out = try folder("out")
    let entry = try await convert(try Fixture.image(at: path("a.png")), .copyTo, to: out)
    let model = AppModel(persistence: store, results: ResultCenter(shows: false))
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    await model.refreshHistory()

    let row = model.undo([entry])
    XCTAssertFalse(model.undo(entry, discard: model.discard), "its row is putting it back")
    XCTAssertTrue(model.results.isBeingUndone(entry.id))
    await row.value

    XCTAssertNil(model.lastError, model.lastError ?? "")
    XCTAssertEqual(model.history.filter(\.isUndone).map(\.id), [entry.id])
    XCTAssertFalse(model.results.isBeingUndone(entry.id))
  }

  /// #87: once it has landed, the same name given again is somebody asking.
  @MainActor
  func test_whatWasPutBackIsForgottenOnceItHasLanded() async throws {
    let source = try Fixture.image(at: path("a_2MB.png"))
    let model = AppModel(persistence: store)
    model.putBackLands = 200_000_000
    model.undo(try await convert(source, .overwrite)) { try FileManager.default.removeItem(at: $0); return nil }
    XCTAssertTrue(model.wroteThis(source), "while it lands")
    try await Task.sleep(nanoseconds: 600_000_000)
    XCTAssertFalse(model.wroteThis(source), "the same name typed again would not be heard")
  }

  /// With no backup there is nothing to put back, and the only copy left is
  /// not thrown away.
  func test_withoutABackupItIsNotOffered() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let entry = try await convert(source, .overwrite, backups: false)
    XCTAssertFalse(Undo.isPossible(for: entry))
    XCTAssertThrowsError(try undo(entry))
    XCTAssertTrue(exists(try XCTUnwrap(entry.outputURL)))
  }

  func test_aMovedOriginalIsNotLost() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let entry = try await convert(source, .moveTo, to: try folder("out"))
    XCTAssertFalse(exists(source))
    XCTAssertFalse(Undo.isPossible(for: entry), "the copy that was made is the only one there is")
    XCTAssertThrowsError(try undo(entry))
    XCTAssertTrue(exists(try XCTUnwrap(entry.outputURL)))
  }

  /// Somebody has put another file where the original was: both are kept.
  func test_aFileNowInTheOriginalsPlaceIsNotOverwritten() async throws {
    let source = try Fixture.image(at: path("a.png")), before = try Data(contentsOf: source)
    let entry = try await convert(source, .overwrite)
    try Data("mine".utf8).write(to: source)
    let restored = try undo(entry)
    XCTAssertEqual(try Data(contentsOf: source), Data("mine".utf8))
    XCTAssertEqual(try Data(contentsOf: XCTUnwrap(restored)), before)
  }

  func test_whatIsAlreadyGoneIsNotOffered() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let entry = try await convert(source, .copyTo, to: try folder("out"))
    try undo(entry)
    XCTAssertFalse(Undo.isPossible(for: entry))
  }

  func test_historyWrittenBeforeBackupsWereRecordedStillLoads() throws {
    let json = #"{"id":"7144E204-662E-4E7A-A990-3DCEF7916560","fileURL":"file:///tmp/a.png","timestamp":0,"status":"completed","duration":1}"#
    XCTAssertNil(try JSONDecoder().decode(ProcessingHistory.self, from: Data(json.utf8)).backupURL)
  }

  func test_anUndoneRunSaysSoInHistory() async throws {
    let source = try Fixture.image(at: path("a.png"))
    let entry = try await convert(source, .copyTo, to: try folder("out"))
    try await store.markUndone(entry.id)
    let kept = try await store.loadHistory().first { $0.id == entry.id }
    XCTAssertEqual(kept?.isUndone, true)
    XCTAssertEqual(kept?.status, .completed)
  }
}

/// Making a file lighter without being told how - and never heavier.
final class LighterTests: BaseTestCase {
  private let scratch = "lighter"

  private func result(_ bytes: Int64) -> ProcessingResult {
    ProcessingResult(outputURL: path("x"), outputSize: bytes, outputDimensions: nil, duration: 0)
  }

  func test_onlyAWorthwhileSavingIsTaken() {
    XCTAssertTrue(Lighter.isWorthIt(from: 1000, to: 800))
    XCTAssertFalse(Lighter.isWorthIt(from: 1000, to: 1000))
    XCTAssertFalse(Lighter.isWorthIt(from: 1000, to: 2000))
    XCTAssertFalse(Lighter.isWorthIt(from: 1000, to: 970), "three per cent is not worth losing quality for")
    XCTAssertFalse(Lighter.isWorthIt(from: 1000, to: 0))
  }

  /// A picture that is already as light as it gets is left exactly as it is.
  func test_nothingIsWrittenWhenItWouldBeHeavier() async throws {
    let tiny = try Fixture.image(at: path("tiny.png"), width: 2, height: 2), before = try Data(contentsOf: tiny)
    let made = try await Lighter.run(try ProcessableFile(url: tiny), coordinator: coordinator(), into: try folder(scratch))
    XCTAssertNil(made)
    XCTAssertEqual(try Data(contentsOf: tiny), before)
    XCTAssertEqual(contents(of: try folder(scratch)), [])
  }

  func test_aHeavyPictureComesOutLighter() async throws {
    let photo = try ProcessableFile(url: Fixture.noise(at: path("photo.png"), width: 800, height: 600))
    let made = try await Lighter.run(photo, coordinator: coordinator(), into: try folder(scratch))
    let size = try XCTUnwrap(made)
    XCTAssertLessThan(size.outputSize, photo.fileSize)
    XCTAssertEqual(contents(of: try folder(scratch)).count, 1)
  }

  /// Written as a photograph, an animation would be its first frame and a
  /// cut-out would have a box around it.
  func test_animationsAndCutOutsAreLeftAlone() throws {
    let cutOut = path("cut.png"), space = CGColorSpaceCreateDeviceRGB()
    let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.5))
    context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    let image = try XCTUnwrap(context.makeImage())
    for (url, type, frames) in [(cutOut, UTType.png, 1), (path("moves.gif"), UTType.gif, 3)] {
      let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil))
      for _ in 0..<frames { CGImageDestinationAddImage(destination, image, nil) }
      XCTAssertTrue(CGImageDestinationFinalize(destination))
      XCTAssertNil(Lighter.preset(for: try ProcessableFile(url: url)), url.lastPathComponent)
    }
  }

  /// What nothing can make lighter is left alone, not failed.
  func test_aFileWithNothingToTakeOffIsLeftAlone() async throws {
    let csv = path("a.csv")
    try "a,b\n1,2\n".write(to: csv, atomically: true, encoding: .utf8)
    let made = try await Lighter.run(try ProcessableFile(url: csv), coordinator: coordinator(), into: try folder(scratch))
    XCTAssertNil(made)
  }
}

/// ⌘Z: what was done without being asked is put back, the newest first, and
/// then the one before it.
@MainActor
final class CommandZTests: BaseTestCase {
  private func card(
    _ name: String, entry: UUID? = UUID(), isPossible: Bool = true, undo: @escaping @MainActor () -> Bool = { true }
  ) -> ResultCard {
    ResultCard(title: name, file: URL(fileURLWithPath: "/\(name)"), before: 2, after: 1, entry: entry, isPossible: { isPossible }, undo: undo)
  }

  func test_eachPressPutsBackTheOneBefore() {
    let center = ResultCenter(shows: false)
    var back: [String] = []
    for name in ["a", "b", "c"] { center.show(card(name) { back.append(name); return true }) }
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["c"])
    XCTAssertTrue(center.undoLast())
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["c", "b", "a"])
    XCTAssertFalse(center.undoLast(), "nothing is left to put back")
    XCTAssertEqual(back.count, 3)
  }

  /// Its row's Undo is putting it back: the key and the card's button wait,
  /// and do not run a second undo over the first, nor say it went wrong.
  func test_whatARowIsPuttingBack_isNotPutBackTwice() {
    let center = ResultCenter(shows: false), busy = UUID()
    var back: [String] = []
    let one = card("a", entry: busy) { back.append("a"); return true }
    center.show(one)
    center.isBeingUndone = { $0 == busy }
    XCTAssertFalse(center.undo(one.id))
    XCTAssertFalse(center.undoLast())
    XCTAssertEqual(back, [])
    XCTAssertNil(center.couldNotUndo[one.id], "nothing went wrong")
    center.isBeingUndone = { _ in false }
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["a"])
  }

  /// It does not vanish under the hand: it says what happened to it first.
  func test_theCardSaysItWasPutBack_beforeItGoes() {
    let center = ResultCenter(shows: false), one = card("a")
    center.show(one)
    XCTAssertFalse(center.undone.contains(one.id))
    center.undoLast()
    XCTAssertTrue(center.undone.contains(one.id))
    XCTAssertEqual(center.cards.map(\.id), [one.id], "still there, saying so")
  }

  func test_whatCanNoLongerBePutBackIsPassedOver() {
    let center = ResultCenter(shows: false)
    var back: [String] = []
    let gone = card("gone", isPossible: false) { back.append("gone"); return true }
    center.show(card("a") { back.append("a"); return true })
    center.show(gone)
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["a"])
    XCTAssertTrue(center.tooLate.contains(gone.id))
    XCTAssertFalse(center.undone.contains(gone.id))
  }

  /// Something went wrong, and it could still be put back: the next press is
  /// for the same one, not for the one before it without a word.
  func test_whenPuttingBackGoesWrong_theSameOneIsTriedAgain() {
    let center = ResultCenter(shows: false)
    var back: [String] = [], isBroken = true
    let last = card("b") { if isBroken { return false }; back.append("b"); return true }
    center.show(card("a") { back.append("a"); return true })
    center.show(last)
    XCTAssertFalse(center.undoLast())
    XCTAssertEqual(back, [], "the one before is left alone")
    XCTAssertFalse(center.tooLate.contains(last.id), "it is not too late for it")
    isBroken = false
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["b"])
  }

  /// A picture on the clipboard has no row in History. An hour later the
  /// clipboard is somebody else's: it is put back only while its card is up.
  func test_withNoRowInHistory_itIsPutBackOnlyWhileItsCardIsUp() {
    let center = ResultCenter(shows: false)
    var back = 0
    let copied = card("copied", entry: nil) { back += 1; return true }
    center.show(copied)
    center.close(copied.id)
    XCTAssertFalse(center.undoLast())
    XCTAssertEqual(back, 0)
    center.show(card("again", entry: nil) { back += 1; return true })
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, 1)
  }

  /// In Forge's own window the key works long after the card has left.
  func test_aCardThatHasGoneIsStillPutBack() {
    let center = ResultCenter(shows: false), one = card("a")
    center.show(one)
    center.close(one.id)
    XCTAssertTrue(center.undoLast())
  }

  func test_putBackByItsButton_itIsNotPutBackAgain() {
    let center = ResultCenter(shows: false)
    var back: [String] = []
    let first = card("a") { back.append("a"); return true }, second = card("b") { back.append("b"); return true }
    center.show(first)
    center.show(second)
    XCTAssertTrue(center.undo(second.id))
    XCTAssertTrue(center.undoLast())
    XCTAssertEqual(back, ["b", "a"])
    XCTAssertFalse(center.undoLast())
  }

  /// A watched folder with a preset of its own shows no card for each file,
  /// and what it did is put back all the same.
  func test_whatWasDoneWithoutACardIsPutBackToo() {
    let center = ResultCenter(shows: false)
    center.remember(card("a"))
    XCTAssertEqual(center.cards.count, 0)
    XCTAssertTrue(center.undoLast())
  }

  /// History and the menu bar say which row the key would put back.
  func test_itSaysWhichRowOfHistoryIsNext() {
    let center = ResultCenter(shows: false), older = UUID(), newer = UUID()
    XCTAssertNil(center.next)
    center.show(card("a", entry: older))
    center.show(card("b", entry: newer))
    XCTAssertEqual(center.next, newer)
    center.undoLast()
    XCTAssertEqual(center.next, older)
    center.undoLast()
    XCTAssertNil(center.next)
  }

  /// Put back from its row in History: the card says so, and the key moves on.
  func test_putBackFromHistory_theKeyMovesOn() {
    let center = ResultCenter(shows: false), older = UUID(), newer = UUID()
    var back = 0
    let last = card("b", entry: newer) { back += 1; return true }
    center.show(card("a", entry: older))
    center.show(last)
    center.wasUndone(entry: newer)
    XCTAssertTrue(center.undone.contains(last.id))
    XCTAssertEqual(center.next, older)
    XCTAssertEqual(back, 0, "it was put back already")
  }

  /// The key is taken from the Finder only while there is a card it would
  /// put back: one that already says Undone is not one.
  func test_thereIsACardToPutBackOnlyUntilItIs() {
    let center = ResultCenter(shows: false)
    XCTAssertFalse(center.hasCardToUndo)
    center.remember(card("quiet"))
    XCTAssertFalse(center.hasCardToUndo, "nothing is on screen")
    center.show(card("a"))
    XCTAssertTrue(center.hasCardToUndo)
    center.undoLast()
    XCTAssertFalse(center.hasCardToUndo)
    center.show(card("gone", isPossible: false))
    XCTAssertFalse(center.hasCardToUndo, "the Finder keeps its key for what cannot be put back")
  }

  // MARK: - In the app

  private func waitFor(_ seconds: Double = 12, _ done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
  }

  private func model() -> AppModel {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false))
    // Deleted rather than put in the Trash: the Trash is somebody's.
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    return model
  }

  func test_aFileRenamedByHandIsPutBackByTheKey() async throws {
    let model = model()
    let home = try folder("home"), pdf = try Fixture.pdf(at: home.appendingPathComponent("foto.pdf"), pages: 1), jpg = home.appendingPathComponent("foto.jpg")
    try FileManager.default.moveItem(at: pdf, to: jpg)
    await model.renamedByHand(jpg, before: "foto.pdf")
    XCTAssertEqual(Signature.fits(jpg, "jpg"), true)
    XCTAssertNotNil(model.nextUndo, "History knows which row is next")
    XCTAssertTrue(model.undoLast())
    XCTAssertTrue(exists(pdf), "the original is back")
    XCTAssertFalse(exists(jpg))
    XCTAssertNil(model.nextUndo)
    XCTAssertFalse(model.undoLast())
    XCTAssertNil(model.lastError)
  }

  /// A name with a word in it, in a watched folder: a card comes up for it,
  /// and the key takes what was made away.
  func test_aNameInAWatchedFolderShowsACard_andIsPutBackByTheKey() async throws {
    let model = model()
    // A new Mac starts quiet and shows nothing for what was done; this is
    // about the card.
    model.settings.resultStyle = .corner
    let home = try folder("watched"), source = try Fixture.image(at: home.appendingPathComponent("a.png"), width: 400, height: 300)
    let before = try Data(contentsOf: source), named = home.appendingPathComponent("a_100px.png")
    model.addFolder(url: home, presetID: AppModel.noPreset, mode: .copyTo, destination: home, subfolders: .none, converts: .renamedOrPlaced)
    defer { model.folders.forEach { model.toggleFolder($0, active: false) } }
    try await Task.sleep(nanoseconds: 800_000_000)
    try FileManager.default.moveItem(at: source, to: named)
    try await waitFor { !model.results.cards.isEmpty }
    let made = try XCTUnwrap(model.results.cards.first?.file)
    XCTAssertTrue(exists(made))
    XCTAssertNotEqual(try Data(contentsOf: made), before, "it was made smaller")
    XCTAssertTrue(model.undoLast())
    // Where the original is kept it is replaced, and put back under its name.
    XCTAssertEqual(contents(of: home), ["a_100px.png"], "what was made is taken away")
    XCTAssertEqual(try Data(contentsOf: named), before, "and the original is as it was")
    XCTAssertNil(model.lastError)
  }

  /// Undone from its row in History, the key does not undo it a second time.
  func test_putBackFromItsRow_theKeyHasNothingLeft() async throws {
    let model = model()
    let home = try folder("home"), pdf = try Fixture.pdf(at: home.appendingPathComponent("foto.pdf"), pages: 1), jpg = home.appendingPathComponent("foto.jpg")
    try FileManager.default.moveItem(at: pdf, to: jpg)
    await model.renamedByHand(jpg, before: "foto.pdf")
    let entry = try XCTUnwrap(model.history.first)
    XCTAssertTrue(model.undo(entry, discard: model.discard))
    XCTAssertNil(model.nextUndo)
    XCTAssertFalse(model.undoLast())
    XCTAssertNil(model.lastError)
  }

  /// A card that is clicked opens History, and not over the editor.
  func test_aClickedCardOpensHistory() {
    let model = model()
    var shown = 0
    model.showWindow = { shown += 1 }
    model.section = .process
    model.results.open(nil)
    XCTAssertEqual(model.section, .history)
    XCTAssertEqual(shown, 1)
    model.section = .presets
    model.presetEditor = PresetEditorRequest(preset: nil)
    model.results.open(nil)
    XCTAssertEqual(model.section, .presets, "the editor covers the window, and is not left without being asked")
  }
}

/// ⌘Z taken from the Finder, and given back.
final class UndoKeyTests: XCTestCase {
  func test_itIsTakenFromTheFinderOnly_andOnlyWhileACardIsUp() {
    XCTAssertTrue(UndoKey.isWanted(cardUp: true, front: "com.apple.finder"))
    XCTAssertFalse(UndoKey.isWanted(cardUp: false, front: "com.apple.finder"))
    XCTAssertFalse(UndoKey.isWanted(cardUp: true, front: "com.apple.TextEdit"), "anywhere else ⌘Z is somebody's typing")
    XCTAssertFalse(UndoKey.isWanted(cardUp: true, front: nil))
  }

  /// The key that types z on this keyboard, wherever it is: on a French one
  /// it is not where it is on an Italian one.
  @MainActor
  func test_theKeyIsTheOneThatTypesZ() {
    XCTAssertNotNil(UndoKey.keyCode(typing: "z"))
    XCTAssertNil(UndoKey.keyCode(typing: "\u{1F528}"), "no key types a hammer")
  }

  @MainActor
  func test_itIsHeld_andLetGo() {
    let key = UndoKey()
    XCTAssertFalse(key.isHeld)
    key.hold(true)
    XCTAssertTrue(key.isHeld)
    key.hold(true)
    XCTAssertTrue(key.isHeld)
    key.hold(false)
    XCTAssertFalse(key.isHeld)
  }

  /// Somebody else has the key already: it is not said to be held, and the
  /// button on the card is still there.
  @MainActor
  func test_takenBySomebodyElse_itIsNotHeld() {
    let first = UndoKey(), second = UndoKey()
    first.hold(true)
    defer { first.hold(false) }
    second.hold(true)
    XCTAssertFalse(second.isHeld)
    XCTAssertTrue(first.isHeld)
  }

  /// While text is being written the key is the text's.
  @MainActor
  func test_whileTextIsBeingWrittenTheKeyIsTheTexts() {
    XCTAssertTrue(ForgeCommands.isWritingText(NSTextView()))
    XCTAssertFalse(ForgeCommands.isWritingText(NSView()))
    XCTAssertFalse(ForgeCommands.isWritingText(nil))
  }
}
