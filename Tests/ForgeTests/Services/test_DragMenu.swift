import AppKit
import XCTest
import UniformTypeIdentifiers
@testable import Forge

final class HoldKeysTests: XCTestCase {
  /// The recorder says each key by its sign and its name, side by side.
  func test_eachSignIsSaidWithItsName() {
    XCTAssertEqual(KeyRecorder.spelled([.option, .command]), "⌥ Option ⌘ Command")
  }

  func test_exactlyTheKeysChosen() {
    XCTAssertTrue(HoldKeys.shift.areHeld(.shift))
    XCTAssertTrue(HoldKeys.shift.areHeld([.shift, .capsLock]), "Caps Lock is not being held")
    XCTAssertFalse(HoldKeys.shift.areHeld([.shift, .command]), "somebody else's shortcut")
    XCTAssertFalse(HoldKeys.shift.areHeld([]))
    XCTAssertTrue(HoldKeys([.control, .option]).areHeld([.control, .option]))
    XCTAssertFalse(HoldKeys([]).areHeld([]), "no key is not every drag")
  }

  func test_theLastKeyStays() {
    XCTAssertEqual(HoldKeys.shift.toggling(.shift), .shift)
    XCTAssertEqual(HoldKeys.shift.toggling(.option), [.shift, .option])
    XCTAssertEqual(HoldKeys([.shift, .option]).toggling(.shift), .option)
  }

  func test_settingsKeepTheKeys_andOldOnesAreReadWithShift() throws {
    var settings = AppSettings()
    XCTAssertFalse(settings.dragMenu, "off until somebody turns it on")
    settings.dragMenu = true
    settings.dragMenuKeys = [.control, .option]
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(back, settings)
    let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    XCTAssertEqual(old.dragMenuKeys, .shift)
    XCTAssertFalse(old.dragMenu)
    let strange = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"dragMenuKeys":0}"#.utf8))
    XCTAssertEqual(strange.dragMenuKeys, .shift)
  }
}

@MainActor
final class DragMenuTests: BaseTestCase {
  private final class FakeHand {
    var count = 1
    var files: [URL] = []
    var flags: NSEvent.ModifierFlags = []
    var isDown = false
    var mouse = NSPoint(x: 500, y: 300)
    var time: TimeInterval = 0
  }

  private let fake = FakeHand()

  private func menu() -> DragMenu {
    let fake = fake
    let menu = DragMenu(hand: .init(
      changeCount: { fake.count }, files: { fake.files }, mouse: { fake.mouse }, flags: { fake.flags }, isDown: { fake.isDown }
    ), shows: false)
    menu.now = { fake.time }
    return menu
  }

  /// Left and right four times, quickly, looked at as the timer would.
  private func shake(_ menu: DragMenu) {
    for stroke in 0..<4 {
      for _ in 0..<3 {
        fake.mouse.x += (stroke.isMultiple(of: 2) ? 1 : -1) * 27
        fake.time += 0.05
        menu.look()
      }
    }
  }

  /// Pick something up, as the Finder does it.
  private func pickUp(_ files: [URL], with menu: DragMenu) {
    menu.pressed()
    fake.isDown = true
    fake.count += 1
    fake.files = files
    menu.dragged()
  }

  private func settle(_ seconds: Double = 0.4) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

  func test_theKeyBringsTheMenuUp_andOnlyTheKey() async throws {
    let menu = menu(), file = try Fixture.image(at: path("a.png"))
    pickUp([file], with: menu)
    try await settle()
    XCTAssertNil(menu.session, "dragging alone is nobody's business")
    fake.flags = .shift
    try await settle()
    XCTAssertEqual(menu.session?.files.map(\.url.lastPathComponent), ["a.png"])
    fake.flags = []
    try await settle()
    XCTAssertNotNil(menu.session, "the key can be let go once it is up")
  }

  /// The pasteboard still holds the last drag when text is selected with ⇧.
  func test_withShaking_aShakeBringsItUp_andTheKeysDoNot() async throws {
    let menu = menu()
    menu.trigger = .shake
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    XCTAssertNil(menu.session, "Shift does nothing while shaking opens it")
    fake.flags = []
    shake(menu)
    try await settle()
    XCTAssertNotNil(menu.session)
  }

  func test_withShift_aShakeDoesNothing() async throws {
    let menu = menu()
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    shake(menu)
    try await settle()
    XCTAssertNil(menu.session)
  }

  func test_aShakeIsSaidOnceADrag_andAgainTheNext() async throws {
    let menu = menu()
    menu.trigger = .shake
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    shake(menu)
    try await settle()
    let first = try XCTUnwrap(menu.session)
    fake.isDown = false
    try await settle(1)
    XCTAssertNil(menu.session, "let go of, it goes")
    pickUp([try Fixture.image(at: path("b.png"))], with: menu)
    shake(menu)
    try await settle()
    let second = try XCTUnwrap(menu.session)
    XCTAssertFalse(first === second)
  }

  func test_theTrigger_isKept_andShiftWhereNothingIsSaid() throws {
    XCTAssertEqual(AppSettings().dragMenuTrigger, .shift)
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).dragMenuTrigger, .shift)
    var settings = AppSettings()
    settings.dragMenuTrigger = .shake
    XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).dragMenuTrigger, .shake)
    XCTAssertEqual(AppSettings.DragMenuTrigger.shift.title(keys: .shift), "Shift")
    XCTAssertEqual(AppSettings.DragMenuTrigger.shift.caption(keys: .shift), "Hold Shift while you drag a file.")
    XCTAssertEqual(AppSettings.DragMenuTrigger.shake.caption(keys: .shift), "Drag a file and shake it left and right.")
  }

  func test_anOldDragIsNotANewOne() async throws {
    let menu = menu()
    fake.files = [try Fixture.image(at: path("old.png"))]
    fake.count += 5
    fake.flags = .shift
    fake.isDown = true
    menu.pressed()
    menu.dragged()
    try await settle()
    XCTAssertNil(menu.session)
  }

  func test_whatForgeCannotReadBringsNothingUp() async throws {
    let menu = menu(), odd = path("notes.zzz")
    try Data("x".utf8).write(to: odd)
    fake.flags = .shift
    pickUp([odd], with: menu)
    try await settle()
    XCTAssertNil(menu.session)
    XCTAssertTrue(menu.isWatching)
    fake.isDown = false
    try await settle()
    XCTAssertFalse(menu.isWatching, "nothing is looked at between drags")
  }

  func test_letGoElsewhere_itGoes() async throws {
    let menu = menu()
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    XCTAssertNotNil(menu.session)
    fake.isDown = false
    try await settle(1.2)
    XCTAssertNil(menu.session)
  }

  func test_droppedOnAChoice_convertsToIt() async throws {
    let menu = menu()
    var asked: [RulePreset] = []
    menu.convert = { file, preset in asked.append(preset); return [file.url] }
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png")), try Fixture.image(at: path("b.png"))], with: menu)
    try await settle()
    let session = try XCTUnwrap(menu.session)
    fake.isDown = false // up before the drop is delivered
    try await settle(0.2)
    XCTAssertTrue(menu.dropped(on: .init(question: .format, answer: .format(.jpeg)), of: session))
    try await settle()
    XCTAssertEqual(asked.map(\.actions), [[.convertFormat(to: .jpeg)], [.convertFormat(to: .jpeg)]])
    guard case .done(let outputs) = session.state else { return XCTFail("\(session.state)") }
    XCTAssertEqual(outputs.count, 2)
  }

  func test_droppedOnTheMenu_waitsForAClick() async throws {
    let menu = menu()
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    let session = try XCTUnwrap(menu.session)
    XCTAssertTrue(menu.dropped(on: nil, of: session))
    fake.isDown = false
    try await settle(1)
    guard case .asking = session.state else { return XCTFail("\(session.state)") }
    XCTAssertFalse(menu.dropped(on: nil, of: session), "a later drag is not about these files")
  }

  func test_leftWaiting_itGoesWithAClickElsewhere() async throws {
    let menu = menu()
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    let session = try XCTUnwrap(menu.session)
    XCTAssertTrue(menu.dropped(on: nil, of: session))
    fake.isDown = false
    try await settle(1)
    XCTAssertEqual(menu.open.count, 1)
    menu.pressed()
    XCTAssertEqual(menu.open.count, 0)
  }

  /// Stopping a conversion is said with the ✕, not by clicking on something:
  /// a click elsewhere only takes it off the screen.
  func test_aClickElsewhereStopsNothingThatIsRunning() async throws {
    let menu = menu()
    var finished = false
    menu.convert = { file, _ in try await Task.sleep(nanoseconds: 600_000_000); finished = true; return [file.url] }
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    let session = try XCTUnwrap(menu.session)
    XCTAssertTrue(menu.dropped(on: .init(question: .format, answer: .format(.jpeg)), of: session))
    fake.isDown = false
    try await settle(0.2)
    menu.pressed()
    XCTAssertFalse(menu.isShown(session), "a click elsewhere puts it away")
    XCTAssertEqual(menu.open.count, 1, "and it goes on converting, out of sight")
    try await settle(0.8)
    XCTAssertTrue(finished)
    XCTAssertEqual(menu.open.count, 0, "done, it is gone for good")
  }

  /// Done, it goes with a click elsewhere as well.
  func test_doneItGoesWithAClickElsewhere() async throws {
    let menu = menu()
    menu.convert = { file, _ in [file.url] }
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png"))], with: menu)
    try await settle()
    let session = try XCTUnwrap(menu.session)
    XCTAssertTrue(menu.dropped(on: .init(question: .format, answer: .format(.jpeg)), of: session))
    fake.isDown = false
    try await settle(0.5)
    guard case .done = session.state else { return XCTFail("\(session.state)") }
    XCTAssertTrue(menu.isShown(session))
    menu.pressed()
    XCTAssertEqual(menu.open.count, 0)
  }

  func test_kindsThatDoNotMixSaySo() async throws {
    let menu = menu(), text = path("a.txt")
    try Data("x".utf8).write(to: text)
    fake.flags = .shift
    pickUp([try Fixture.image(at: path("a.png")), text], with: menu)
    try await settle()
    XCTAssertEqual(menu.session?.isMixed, true)
    XCTAssertEqual(menu.session?.questions, [])
  }

  func test_neverAMoveOrADelete() {
    XCTAssertEqual(DropTiles.operation(of: [.copy, .move, .delete]), .copy)
    XCTAssertEqual(DropTiles.operation(of: [.generic, .move]), .generic)
    XCTAssertEqual(DropTiles.operation(of: .link), .link)
    XCTAssertEqual(DropTiles.operation(of: [.move, .delete]), [])
  }

  func test_theChoiceUnderTheFile() {
    let tiles = DropTiles(), jpeg = DropTiles.Tile(question: .format, answer: .format(.jpeg))
    tiles.frames[jpeg] = CGRect(x: 10, y: 10, width: 50, height: 20)
    tiles.move(to: CGPoint(x: 20, y: 15))
    XCTAssertEqual(tiles.over, jpeg)
    tiles.move(to: CGPoint(x: 62, y: 15))
    XCTAssertEqual(tiles.over, jpeg, "in the gap beside it")
    tiles.move(to: CGPoint(x: -4, y: 2))
    XCTAssertNil(tiles.over)
    tiles.move(to: nil)
    XCTAssertNil(tiles.over)
  }

  /// It takes the file before the file is quite there, and the nearer takes it.
  func test_aChoicePulls_andTheNearestWins() {
    let tiles = DropTiles(), jpeg = DropTiles.Tile(question: .format, answer: .format(.jpeg)), tiff = DropTiles.Tile(question: .format, answer: .format(.tiff))
    tiles.frames = [jpeg: CGRect(x: 10, y: 10, width: 50, height: 20), tiff: CGRect(x: 72, y: 10, width: 50, height: 20)]
    tiles.move(to: CGPoint(x: 35, y: 38))
    XCTAssertEqual(tiles.over, jpeg, "eight points below it")
    tiles.move(to: CGPoint(x: 70, y: 20))
    XCTAssertEqual(tiles.over, tiff)
    tiles.move(to: CGPoint(x: 65, y: 20))
    XCTAssertEqual(tiles.over, tiff, "a wobble on the edge changes nothing")
    tiles.move(to: CGPoint(x: 61, y: 20))
    XCTAssertEqual(tiles.over, jpeg)
    tiles.more = CGRect(x: 10, y: 34, width: 112, height: 20)
    tiles.move(to: CGPoint(x: 35, y: 36))
    XCTAssertNil(tiles.over, "on what opens the rest, nothing else is meant")
  }
}

/// The menu itself, laid out as it is on screen.
@MainActor
final class DragMenuLayoutTests: BaseTestCase {
  func test_everyChoiceCanBeDroppedOn() async throws {
    let file = try ProcessableFile(url: Fixture.image(at: path("big.png"), width: 2400, height: 1600))
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: file, convert: { _, _ in [] })
    let tiles = DropTiles()
    tiles.isLive = true
    let panel = AskPanel(session: session, tiles: tiles) {}
    panel.appear(takingKeys: false)
    defer { panel.close() }
    try await Task.sleep(nanoseconds: 1_500_000_000)
    func tilesOf(_ questions: [AskRequest.Question]) -> Set<DropTiles.Tile> {
      Set(questions.flatMap { question in session.choices(for: question).map { DropTiles.Tile(question: question, answer: $0.value) } })
    }
    XCTAssertEqual(tilesOf(session.shownQuestions), Set(tiles.frames.keys), "what is folded takes nothing")
    XCTAssertNotNil(tiles.more)
    tiles.openMore()
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertEqual(tilesOf(session.questions), Set(tiles.frames.keys))
    XCTAssertNil(tiles.more, "or an opened menu would go on opening")
  }

  /// Anywhere on the screen, letting go at once is letting go outside it.
  func test_itNeverComesUpUnderThePointer() {
    let screen = NSRect(x: 0, y: 0, width: 1470, height: 890), size = NSSize(width: 400, height: 476)
    for x in stride(from: 0.0, through: 1470, by: 35) {
      for y in stride(from: 0.0, through: 890, by: 35) {
        let mouse = NSPoint(x: x, y: y)
        let frame = NSRect(origin: AskPanel.origin(for: size, at: mouse, in: screen), size: size)
        XCTAssertFalse(frame.contains(mouse), "\(mouse)")
        XCTAssertTrue(screen.contains(frame), "\(mouse)")
      }
    }
  }

  /// Brought up by a drag, its choices are level with the file being held.
  func test_itsChoicesComeUpLevelWithTheFile() {
    let screen = NSRect(x: 0, y: 0, width: 1470, height: 890), size = NSSize(width: 400, height: 300)
    for x in stride(from: 0.0, through: 1470, by: 35) {
      for y in stride(from: 0.0, through: 890, by: 35) {
        let mouse = NSPoint(x: x, y: y), lead = AskPanel.lead(of: size.height)
        let frame = NSRect(origin: AskPanel.origin(for: size, at: mouse, in: screen, lead: lead), size: size)
        XCTAssertFalse(frame.contains(mouse), "\(mouse)")
        XCTAssertTrue(screen.contains(frame), "\(mouse)")
      }
    }
    let middle = NSPoint(x: 600, y: 450)
    let top = AskPanel.origin(for: size, at: middle, in: screen, lead: AskPanel.lead(of: size.height)).y + size.height
    let choices = (top - AskView.headerHeight + (top - size.height)) / 2
    XCTAssertEqual(choices, middle.y, accuracy: 1)
  }

  /// Every choice of a section is as wide as the next, and wide enough to be read.
  func test_asManyColumnsAsTheWordsAllow() {
    XCTAssertEqual(AskView.columns(for: ["JPEG", "HEIC", "WEBP"]), 4)
    XCTAssertEqual(AskView.columns(for: ["Compress", "Instagram Square", "PNG → JPEG"]), 2)
    XCTAssertEqual(AskView.columns(for: []), 4)
  }

  /// Seven formats leave a place in a row of four, and it is given to the window
  /// the rest is done in. Eight leave none.
  func test_thePlaceLeftOverIsForCuttingByHand() {
    XCTAssertEqual(AskView.leftOver(7, in: 4), 1)
    XCTAssertEqual(AskView.leftOver(6, in: 4), 2)
    XCTAssertEqual(AskView.leftOver(8, in: 4), 0)
    XCTAssertEqual(AskView.leftOver(0, in: 4), 0)
  }

  /// Two hundred points is a hand's width; it was nearly three hundred to the nearest.
  func test_theNearestFormatIsCloseToTheFile() async throws {
    let file = try ProcessableFile(url: Fixture.image(at: path("big.png"), width: 2400, height: 1600))
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: file, convert: { _, _ in [] })
    session.suggest = { _ in [] }
    let tiles = DropTiles()
    tiles.isLive = true
    let panel = AskPanel(session: session, tiles: tiles) {}
    panel.appear(takingKeys: false)
    defer { panel.close() }
    try await Task.sleep(nanoseconds: 1_000_000_000)
    let pointer = CGPoint(x: -14, y: AskPanel.lead(of: panel.frame.height))
    let formats = tiles.frames.filter { $0.key.question == .format }.map { frame in
      hypot(max(frame.value.minX - pointer.x, 0), max(frame.value.minY - pointer.y, 0, pointer.y - frame.value.maxY))
    }
    XCTAssertLessThan(try XCTUnwrap(formats.min()), 60)
    XCTAssertEqual(Set(tiles.frames.filter { $0.key.question == .format }.map { $0.value.size.width.rounded() }).count, 1, "all as wide")
    XCTAssertEqual(Set(tiles.frames.filter { $0.key.question == .format }.map { $0.value.size.height.rounded() }).count, 1, "all as tall")
  }

  func test_aFileHeldOverAChoice_thenDropped() async throws {
    let file = try ProcessableFile(url: Fixture.image(at: path("big.png"), width: 2400, height: 1600))
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: file, convert: { _, _ in [] })
    let tiles = DropTiles(), jpeg = DropTiles.Tile(question: .format, answer: .format(.jpeg))
    tiles.isLive = true
    var landed: [DropTiles.Tile?] = []
    tiles.drop = { landed.append($0); return true }
    let panel = AskPanel(session: session, tiles: tiles) {}
    panel.appear(takingKeys: false)
    defer { panel.close() }
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let place = try XCTUnwrap(tiles.frames[jpeg])
    let held = HeldFile(at: NSPoint(x: place.midX, y: panel.frame.height - place.midY))
    XCTAssertEqual(panel.target.draggingUpdated?(held), .copy)
    XCTAssertEqual(tiles.over, jpeg)
    XCTAssertEqual(panel.target.performDragOperation?(held), true)
    XCTAssertEqual(landed, [jpeg])
    XCTAssertNil(tiles.over)
  }
}

final class HeldFile: NSObject, NSDraggingInfo {
  let draggingLocation: NSPoint
  let draggingPasteboard: NSPasteboard
  init(at point: NSPoint, on pasteboard: NSPasteboard = NSPasteboard(name: .drag)) {
    draggingLocation = point
    draggingPasteboard = pasteboard
  }
  var draggingDestinationWindow: NSWindow? { nil }
  var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .delete] }
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 1 }
  var draggingFormation: NSDraggingFormation = .default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }
  func slideDraggedImage(to screenPoint: NSPoint) {}
  func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
  func resetSpringLoading() {}
}

/// Orange is never all that says a size is more than the original.
final class BiggerSaidTests: XCTestCase {
  func test_aBiggerSize_saysSoInWords() {
    XCTAssertEqual(SizeWords.said("3.8 MB", isBigger: true), "3.8 MB, bigger")
    XCTAssertEqual(SizeWords.said("120 kB", isBigger: false), "120 kB")
  }
}

/// The drag menu's header over a choice: what it would make, said as History
/// says what was made, and shown on the picture.
final class ForesightTests: XCTestCase {
  private let png = UTType.png, size: Int64 = 851_000, shape = Dimensions(width: 1200, height: 800)

  private func seen(_ chain: [Forge.Operation], _ bytes: Int64?, _ out: Dimensions?) throws -> Foresight {
    try XCTUnwrap(Foresight.of(png, size: size, shape: shape, chain: chain, made: AskSession.Weight(bytes: bytes, shape: out)))
  }

  private func changed(_ seen: Foresight) -> [String] { seen.parts.filter { $0.ink == .changed }.map(\.text) }

  func test_atRest_itSaysWhatTheFileIs() {
    XCTAssertEqual(Foresight.atRest(png, size: size, shape: shape), "PNG · 851 kB · 1200 × 800")
    XCTAssertEqual(Foresight.atRest(png, size: size, shape: nil), "PNG · 851 kB")
  }

  func test_anotherFormat_saysTheFormatAndTheWeight_whiteWhereItChanges() throws {
    let seen = try seen([.convertFormat(to: .jpeg), .quality(level: 80)], 25_000, shape)
    XCTAssertEqual(seen.sentence, "becomes JPEG · 25 kB, 97% smaller", "the quality number is the editor's alone")
    XCTAssertEqual(changed(seen), ["JPEG", "25 kB, 97% smaller"])
    XCTAssertEqual(seen.look, .same)
    XCTAssertEqual(seen.tile, "25 kB")
  }

  func test_aCrop_saysTheBox_andShowsWhatIsCutAway() throws {
    let seen = try seen([.convertFormat(to: .jpeg), .resize(width: 1080, height: 1080, fitMode: .cropCenter), .quality(level: 85)], 120_000, Dimensions(width: 1080, height: 1080))
    XCTAssertEqual(seen.shortSentence, "becomes a 1080 × 1080 JPEG, cut from the middle")
    XCTAssertEqual(seen.sentence, "becomes a 1080 × 1080 JPEG, cut from the middle · 120 kB", "the weight goes first where there is no room")
    XCTAssertEqual(changed(seen), ["1080 × 1080"])
    guard case .cut(let kept) = seen.look else { return XCTFail("\(seen.look)") }
    XCTAssertEqual(kept.minX, 1.0 / 6, accuracy: 0.001, "a square from the middle of three by two")
    XCTAssertEqual(kept.width, 2.0 / 3, accuracy: 0.001)
    XCTAssertEqual(kept.minY, 0)
    XCTAssertEqual(kept.height, 1)
    XCTAssertEqual(seen.tile, "1080 × 1080")
  }

  func test_aResize_saysTheNewSize_andShowsItSmaller() throws {
    let seen = try seen([.convertFormat(to: .jpeg), .resize(width: 800, height: nil, fitMode: .proportional)], 30_000, Dimensions(width: 800, height: 533))
    XCTAssertEqual(seen.sentence, "becomes JPEG, 800 × 533 · 30 kB")
    XCTAssertEqual(changed(seen), ["800 × 533"])
    guard case .shrunk(let scale) = seen.look else { return XCTFail("\(seen.look)") }
    XCTAssertEqual(scale, 533.0 / 800, accuracy: 0.001)
    XCTAssertEqual(seen.tile, "800 × 533")
  }

  func test_heavier_isOrange_andSaidInWords_onTheTileToo() throws {
    let seen = try seen([.convertFormat(to: .tiff)], 3_800_000, shape)
    XCTAssertEqual(seen.sentence, "becomes TIFF · 3.8 MB, bigger")
    XCTAssertEqual(seen.parts.last?.ink, .bigger)
    XCTAssertEqual(changed(seen), ["TIFF"])
    XCTAssertEqual(seen.tile, "↑ 3.8 MB")
    XCTAssertEqual(seen.tileSpoken, "3.8 MB, bigger")
    XCTAssertFalse(seen.parts.contains(where: \.isSpare), "never left out")
  }

  func test_otherSteps_areSaidInHistorysWords_andTheSameFormatIsGrey() throws {
    let strip = Forge.Operation.stripMetadata(policy: .stripLocation)
    let seen = try seen([strip], 800_000, shape)
    XCTAssertEqual(seen.sentence, "is converted: \(PresetChip.text(strip)) · 800 kB, 6% smaller", "as History says it, ahead")
    XCTAssertEqual(changed(seen), ["800 kB, 6% smaller"])
    XCTAssertEqual(try self.seen([.convertFormat(to: .jpeg), strip], 25_000, shape).sentence, "becomes JPEG, \(PresetChip.text(strip)) · 25 kB, 97% smaller")
    XCTAssertEqual(try self.seen([.quality(level: 70)], 700_000, shape).sentence, "stays PNG · 700 kB, 18% smaller")
  }

  func test_aBoxThatIsNotCut_saysWhatIsDoneToIt_andShowsItSmaller() throws {
    let seen = try seen([.resize(width: 600, height: 600, fitMode: .pad)], 90_000, Dimensions(width: 600, height: 600))
    XCTAssertEqual(seen.shortSentence, "becomes a 600 × 600 PNG, padded out")
    guard case .shrunk = seen.look else { return XCTFail("\(seen.look)") }
  }

  func test_aCropTool_showsTheRectItKeeps_andATurnLooksAsItIs() throws {
    let square = try seen([.tool(.crop(.shape(1, 1)))], 500_000, Dimensions(width: 800, height: 800))
    guard case .cut(let kept) = square.look else { return XCTFail("\(square.look)") }
    XCTAssertEqual(kept.minX, 1.0 / 6, accuracy: 0.001, "the middle 800 of 1200")
    XCTAssertEqual(kept.width, 2.0 / 3, accuracy: 0.001)
    XCTAssertEqual(square.tile, "800 × 800")
    let turned = try seen([.tool(.turn(.right))], 900_000, Dimensions(width: 800, height: 1200))
    XCTAssertEqual(turned.look, .same, "a turn is not a smaller picture")
  }

  func test_aSquareMadeSmaller_isShrunk_notCut() throws {
    let big = Dimensions(width: 2000, height: 2000)
    let seen = try XCTUnwrap(Foresight.of(png, size: size, shape: big, chain: [.resize(width: 1080, height: 1080, fitMode: .cropCenter)], made: AskSession.Weight(bytes: 300_000, shape: Dimensions(width: 1080, height: 1080))))
    guard case .shrunk(let scale) = seen.look else { return XCTFail("\(seen.look)") }
    XCTAssertEqual(scale, 0.54, accuracy: 0.001)
  }

  func test_whatCannotBeMade_hasNothingToSay() {
    XCTAssertNil(Foresight.of(png, size: size, shape: shape, chain: [.convertFormat(to: .jpeg)], made: AskSession.Weight(bytes: nil, shape: nil)))
  }

  func test_aCropThatCutsNothing_looksAsItIs() throws {
    let seen = try seen([.resize(width: 1200, height: 800, fitMode: .cropCenter)], 800_000, shape)
    XCTAssertEqual(seen.look, .same)
    XCTAssertEqual(seen.tile, "800 kB", "nothing about its size changes")
  }
}
