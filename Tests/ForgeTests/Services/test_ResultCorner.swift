import XCTest
@testable import Forge

/// The corner: which card ⌘Z from the Finder undoes, what happens past three,
/// and what a card says when something went wrong.
@MainActor
final class ResultCornerTests: BaseTestCase {
  private func card(
    _ name: String, entry: UUID? = UUID(), isPossible: Bool = true, choices: [ResultCard.Choice] = [],
    undo: @escaping @MainActor () -> Bool = { true }
  ) -> ResultCard {
    ResultCard(
      title: name, file: URL(fileURLWithPath: "/\(name)"), before: 2, after: 1, entry: entry, choices: choices,
      isPossible: { isPossible }, undo: undo
    )
  }

  private func failure(_ name: String) -> ResultCard {
    ResultCard(
      title: name, file: URL(fileURLWithPath: "/\(name)"), before: 0, after: 0, note: "Couldn't convert",
      failure: "Markdown can't become an MP4.", hasUndo: false, undo: { false }
    )
  }

  // MARK: - Only when something is not done

  func test_whenAllIsDone_nothingIsShown_andTheFinderKeepsItsKey() {
    let center = ResultCenter(shows: false)
    center.style = .whenNotDone
    var back: [String] = []
    let quiet = card("a") { back.append("a"); return true }
    center.show(quiet)

    XCTAssertTrue(center.shown.isEmpty, "nothing on screen")
    XCTAssertNil(center.nextCard, "a key is not taken for what cannot be seen")
    XCTAssertTrue(center.undoLast(), "⌘Z in Forge still puts it back")
    XCTAssertEqual(back, ["a"])
  }

  func test_whenSomethingIsNotDone_itIsShown() {
    let center = ResultCenter(shows: false)
    center.style = .whenNotDone
    let failed = failure("notes.md")
    center.show(failed)
    XCTAssertEqual(center.shown.map(\.id), [failed.id])
  }

  func test_anotherStyle_showsWhatWasDone() {
    let center = ResultCenter(shows: false)
    center.style = .corner
    let done = card("a")
    center.show(done)
    XCTAssertEqual(center.shown.map(\.id), [done.id])
    XCTAssertEqual(center.nextCard, done.id)
  }

  /// Beside the file and in the notch there is room for one: the newer
  /// takes the older's place.
  func test_besideTheFile_theNewerTakesThePlaceOfTheOlder() {
    let center = ResultCenter(shows: false)
    center.style = .nearFile
    let older = card("a"), newer = card("b")
    center.show(older)
    center.show(newer)
    XCTAssertEqual(center.shown.map(\.id), [newer.id])
    XCTAssertEqual(center.more, 0, "not pushed out: replaced")
  }

  /// Taking its place, an older card whose only way back is its card is
  /// kept, out of sight: ⌘Z in Forge still puts it back.
  func test_besideTheFile_aCardWithNoRowInHistory_isKeptOutOfSight() {
    for style in [AppSettings.ResultStyle.nearFile, .notch] {
      let center = ResultCenter(shows: false)
      center.style = style
      var back: [String] = []
      let clipboard = card("a", entry: nil) { back.append("a"); return true }
      let newer = card("b", entry: nil) { back.append("b"); return true }
      center.show(clipboard)
      center.show(newer)
      XCTAssertEqual(center.shown.map(\.id), [newer.id], "\(style): room for one")
      XCTAssertTrue(center.cards.contains { $0.id == clipboard.id }, "\(style): kept")
      XCTAssertTrue(center.undoLast())
      XCTAssertTrue(center.undoLast(), "\(style): the older is still put back")
      XCTAssertEqual(back, ["b", "a"])
    }
  }

  func test_besideTheFile_aCardUnderThePointer_isKeptOutOfSight() {
    let center = ResultCenter(shows: false)
    center.style = .nearFile
    let older = card("a"), newer = card("b")
    center.show(older)
    center.held.insert(older.id)
    center.show(newer)
    XCTAssertEqual(center.shown.map(\.id), [newer.id])
    XCTAssertTrue(center.cards.contains { $0.id == older.id }, "not closed under the hand")
    XCTAssertFalse(center.held.contains(older.id), "out of sight, it is not under the pointer: it goes in its time")
  }

  // MARK: - ⌘Z from the Finder
  // MARK: - ⌘Z from the Finder

  func test_fromTheFinder_aCardClosedWithItsCrossIsNotUndone() {
    let center = ResultCenter(shows: false)
    var back: [String] = []
    let shown = card("a") { back.append("a"); return true }, closed = card("b") { back.append("b"); return true }
    center.show(shown)
    center.show(closed)
    center.close(closed.id)

    XCTAssertEqual(center.nextCard, shown.id, "the newest on screen")
    XCTAssertTrue(center.undoShown())
    XCTAssertEqual(back, ["a"])
    XCTAssertTrue(center.undoLast(), "in Forge the one that left is still put back")
    XCTAssertEqual(back, ["a", "b"])
  }

  func test_fromTheFinder_aConversionThatNeverShowedACardIsNotUndone() {
    let center = ResultCenter(shows: false)
    var back: [String] = []
    let shown = card("a") { back.append("a"); return true }
    center.show(shown)
    center.remember(card("quiet") { back.append("quiet"); return true })

    XCTAssertEqual(center.nextCard, shown.id)
    XCTAssertTrue(center.undoShown())
    XCTAssertEqual(back, ["a"])
    XCTAssertFalse(center.undoShown(), "nothing else is on screen")
    XCTAssertEqual(back, ["a"])
  }

  /// Only one card says ⌘Z: the newest that can still be undone.
  func test_theNextCardIsTheNewestThatCanStillBeUndone() {
    let center = ResultCenter(shows: false)
    XCTAssertNil(center.nextCard)
    let older = card("a"), newer = card("b"), gone = card("c", isPossible: false)
    [older, newer, gone].forEach(center.show)
    XCTAssertEqual(center.nextCard, newer.id, "what can no longer be put back is passed over")
    center.undo(newer.id)
    XCTAssertEqual(center.nextCard, older.id, "one that says Undone is not next")
  }

  func test_aCardThatAsksOrFailedIsNeverNext() {
    let center = ResultCenter(shows: false)
    center.show(failure("notes_mp4.md"))
    // As AppModel makes them: a question has nothing to put back.
    center.show(ResultCard(
      title: "q", file: URL(fileURLWithPath: "/q"), before: 0, after: 0, choices: [.init(title: "Leave it") {}],
      hasUndo: false, undo: { true }
    ))
    XCTAssertNil(center.nextCard)
    XCTAssertFalse(center.hasCardToUndo)
  }

  func test_whileANameIsBeingTypedInTheFinder_theKeyIsTheNames() {
    XCTAssertTrue(UndoKey.isWanted(cardUp: true, front: UndoKey.finder, isEditingName: false))
    XCTAssertFalse(UndoKey.isWanted(cardUp: true, front: UndoKey.finder, isEditingName: true))
    XCTAssertTrue(FinderFocus.isTyping(role: "AXTextField"))
    XCTAssertTrue(FinderFocus.isTyping(role: "AXTextArea"))
    XCTAssertFalse(FinderFocus.isTyping(role: "AXOutline"))
    XCTAssertFalse(FinderFocus.isTyping(role: nil))
  }

  // MARK: - More than three

  func test_pastThree_theOldestGoes_andIsCounted() {
    let center = ResultCenter(shows: false)
    for name in ["a", "b", "c", "d", "e"] { center.show(card(name)) }
    XCTAssertEqual(center.cards.map(\.title), ["c", "d", "e"])
    XCTAssertEqual(center.more, 2)
  }

  func test_aClipboardCardThatCanBeUndone_isPushedOutLast() {
    let center = ResultCenter(shows: false)
    center.show(card("clip", entry: nil))
    for name in ["b", "c", "d"] { center.show(card(name)) }
    XCTAssertEqual(center.cards.map(\.title), ["clip", "c", "d"])
    XCTAssertTrue(center.undoLast())
    XCTAssertTrue(center.undoLast(), "the clipboard is still there to put back")
  }

  func test_theOneUnderThePointer_isNeverPushedOut() {
    let center = ResultCenter(shows: false), held = card("a")
    center.show(held)
    center.held.insert(held.id)
    for name in ["b", "c", "d"] { center.show(card(name)) }
    XCTAssertEqual(center.cards.map(\.title), ["a", "c", "d"])
    XCTAssertEqual(center.more, 1)
  }

  func test_aCardThatAsks_isNeverPushedOut() {
    let center = ResultCenter(shows: false), asks = card("q", choices: [.init(title: "Leave it") {}])
    center.show(asks)
    for name in ["b", "c", "d", "e"] { center.show(card(name)) }
    XCTAssertEqual(center.cards.map(\.title), ["q", "d", "e"])
    XCTAssertEqual(center.more, 2)
  }

  /// Where none can go, there are more than three for a while: none is lost.
  func test_whereNoneCanGo_noneIsPushedOut() {
    let center = ResultCenter(shows: false)
    for name in ["a", "b", "c"] { center.show(card(name, choices: [.init(title: "Leave it") {}])) }
    center.show(card("d"))
    XCTAssertEqual(center.cards.count, 4)
    XCTAssertEqual(center.more, 0)
  }

  func test_theMoreCardOpensHistory_andIsCountedAgainFromNothing() {
    let center = ResultCenter(shows: false)
    var opened: [UUID?] = []
    center.open = { opened.append($0) }
    for name in ["a", "b", "c", "d"] { center.show(card(name)) }
    center.showMore()
    XCTAssertEqual(opened, [nil])
    XCTAssertEqual(center.more, 0)

    center.show(card("e"))
    XCTAssertEqual(center.more, 1)
    center.cards.map(\.id).forEach(center.close)
    XCTAssertEqual(center.more, 0, "an empty corner has no others")
  }

  // MARK: - Gone wrong

  func test_aFailureCard_saysWhy_andHasNothingToUndo() {
    let center = ResultCenter(shows: false), failed = failure("notes_mp4.md")
    center.show(failed)
    XCTAssertEqual(center.cards.map(\.id), [failed.id])
    XCTAssertFalse(center.undoLast())
    XCTAssertEqual(failed.spoken, "notes_mp4.md, Markdown can't become an MP4.")
  }

  func test_anUndoThatGoesWrong_saysWhyOnItsCard() {
    let center = ResultCenter(shows: false), entry = UUID()
    var isBroken = true
    let shown = card("a", entry: entry) {
      if isBroken { center.undoFailed(entry: entry, reason: "The disk is full.") }
      return !isBroken
    }
    center.show(shown)
    XCTAssertFalse(center.undoShown())
    XCTAssertEqual(center.couldNotUndo[shown.id], "The disk is full.")
    XCTAssertEqual(center.nextCard, shown.id, "tried again by the next press")

    isBroken = false
    XCTAssertTrue(center.undoShown())
    XCTAssertNil(center.couldNotUndo[shown.id], "tried again, the old reason is not said")
  }

  func test_anUndoThatGoesWrongWithoutAWord_stillSaysSo() {
    let center = ResultCenter(shows: false), shown = card("a", entry: nil) { false }
    center.show(shown)
    XCTAssertFalse(center.undo(shown.id))
    XCTAssertEqual(center.couldNotUndo[shown.id], ResultCenter.unknownReason)
  }

  func test_withNoCardUp_aFailedUndoIsNotClaimed() {
    let center = ResultCenter(shows: false), entry = UUID()
    center.remember(card("quiet", entry: entry))
    XCTAssertFalse(center.undoFailed(entry: entry, reason: "x"), "the window says it instead")
  }

  // MARK: - Time

  /// Left by the pointer it waits a moment more, not the rest of its time.
  func test_leftByThePointer_itWaitsAMomentMore() async throws {
    let center = ResultCenter(shows: false, linger: 300_000_000), shown = card("a")
    center.show(shown)
    center.held.insert(shown.id)
    try await Task.sleep(nanoseconds: 250_000_000)
    center.held.remove(shown.id)
    try await Task.sleep(nanoseconds: 150_000_000)
    XCTAssertEqual(center.cards.map(\.id), [shown.id], "past its own time, but only just left")
    try await Task.sleep(nanoseconds: 600_000_000)
    XCTAssertTrue(center.cards.isEmpty)
  }

  /// Undone, it says so and goes, but not from under the pointer.
  func test_undoneUnderThePointer_itWaits() async throws {
    let center = ResultCenter(shows: false, linger: 100_000_000), shown = card("a")
    center.show(shown)
    center.held.insert(shown.id)
    XCTAssertTrue(center.undoShown())
    try await Task.sleep(nanoseconds: 1_700_000_000)
    XCTAssertEqual(center.cards.map(\.id), [shown.id])
    XCTAssertTrue(center.undone.contains(shown.id))
    center.held.remove(shown.id)
    try await Task.sleep(nanoseconds: 600_000_000)
    XCTAssertTrue(center.cards.isEmpty)
  }

  // MARK: - In the app

  func test_aClickedCard_opensHistoryAtItsRow() {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false))
    model.showWindow = {}
    let entry = UUID()
    model.results.open(entry)
    XCTAssertEqual(model.historyFocus, entry)
    XCTAssertEqual(model.section, .history)
    model.results.open(nil)
    XCTAssertNil(model.historyFocus)
  }
}
