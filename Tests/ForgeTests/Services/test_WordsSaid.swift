import ImageIO
import XCTest
@testable import Forge

/// The card that says what a name came to, and the one that asks.
@MainActor
final class WordCardTests: XCTestCase {
  private func card(lines: [String] = [], choices: [ResultCard.Choice] = [], hasUndo: Bool = true, undo: @escaping @MainActor () -> Bool = { true }) -> ResultCard {
    ResultCard(title: "a", file: URL(fileURLWithPath: "/a"), before: 2, after: 1, lines: lines, choices: choices, hasUndo: hasUndo, undo: undo)
  }

  /// A question is not gone in seven seconds: it waits to be answered, or closed.
  func test_aCardThatAsksWaitsForItsAnswer() async throws {
    let center = ResultCenter(shows: false, linger: 50_000_000)
    let asks = card(choices: [.init(title: "Use _gray") {}], hasUndo: false)
    center.show(card())
    center.show(asks)
    try await Task.sleep(nanoseconds: 500_000_000)
    XCTAssertEqual(center.cards.map(\.id), [asks.id])
  }

  func test_anAnswerIsDone_andTheCardGoes() {
    let center = ResultCenter(shows: false)
    var answered: [String] = []
    let asks = card(choices: [.init(title: "Use _gray") { answered.append("gray") }, .init(title: "Leave it") { answered.append("left") }], hasUndo: false)
    center.show(asks)
    center.choose("Leave it", on: asks.id)
    XCTAssertEqual(answered, ["left"])
    XCTAssertTrue(center.cards.isEmpty)
    center.choose("Use _gray", on: asks.id)
    XCTAssertEqual(answered, ["left"], "it has gone, and is not answered twice")
  }

  /// Nothing was done, so the key has nothing of it to put back, and is not
  /// taken from the Finder for it.
  func test_whereNothingWasDoneThereIsNothingForTheKey() {
    let center = ResultCenter(shows: false)
    var back = 0
    center.show(card(hasUndo: false) { back += 1; return true })
    XCTAssertFalse(center.hasCardToUndo)
    XCTAssertFalse(center.undoLast())
    XCTAssertEqual(back, 0)
  }

  /// The words that were done on one line, and each one passed over on its own.
  func test_theLinesOfAName() {
    let said = NameReport("holiday_800px_foo_privacy_1080p.jpg", before: "holiday.jpg")
    XCTAssertEqual(said.lines, ["_800px _privacy", "_foo skipped: not a word Forge knows", "_1080p skipped: only for videos"])
    XCTAssertEqual(NameReport("photo_privacy.jpg", before: "photo.jpg").reading("privcy", as: "privacy").lines, ["_privcy read as _privacy"])
    XCTAssertEqual(NameReport("holiday.jpg").lines, [])
  }
}

/// A file given words in a watched folder, from the rename to the card.
@MainActor
final class WordsInAWatchedFolderTests: BaseTestCase {
  private var model: AppModel!
  private var home: URL!

  /// A folder watched for names, and nothing else.
  private func watch() throws {
    let model = AppModel(persistence: store, results: ResultCenter(shows: false), help: HelpCenter(shows: false))
    // Deleted rather than put in the Trash: the Trash is somebody's.
    model.discard = { try FileManager.default.removeItem(at: $0); return nil }
    home = try folder("watched")
    model.addFolder(url: home, presetID: AppModel.noPreset, mode: .copyTo, destination: home, subfolders: .none, converts: .renamedOrPlaced)
    addTeardownBlock { @MainActor in model.folders.forEach { model.toggleFolder($0, active: false) } }
    self.model = model
  }

  private func waitFor(_ seconds: Double = 12, _ done: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
  }

  /// A picture that is there when watching begins, renamed once it is known.
  private func rename(to name: String) async throws -> (url: URL, before: Data) {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    let before = try Data(contentsOf: source), named = home.appendingPathComponent(name)
    try await Task.sleep(nanoseconds: 800_000_000)
    try FileManager.default.moveItem(at: source, to: named)
    try await waitFor { !self.model.results.cards.isEmpty }
    return (named, before)
  }

  private func width(of url: URL) -> Int? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
    return properties[kCGImagePropertyPixelWidth] as? Int
  }

  func test_theCardSaysWhatWasDone_andWhatWasPassedOver() async throws {
    let (named, _) = try await rename(to: "a_100px_foo_1080p.png")
    let card = try XCTUnwrap(model.results.cards.first)
    XCTAssertEqual(card.lines, ["_100px", "_foo skipped: not a word Forge knows", "_1080p skipped: only for videos"])
    XCTAssertEqual(card.words.map(\.word), ["100px", "foo", "1080p"], "a row for each word")
    XCTAssertEqual(card.words.map(\.isDone), [true, false, false])
    XCTAssertEqual(width(of: named), 100, "the word among them was done")
    XCTAssertTrue(card.hasUndo)
    try await waitFor { !self.model.history.isEmpty }
    XCTAssertEqual(model.history.first?.words?.map(\.line), ["_100px", "_foo skipped: not a word Forge knows", "_1080p skipped: only for videos"], "and History says the same")
    XCTAssertNil(model.lastError)
  }

  func test_nothingUnderstood_nothingIsDone_andTheCardSaysWhy() async throws {
    let (named, before) = try await rename(to: "a_foo.png")
    let card = try XCTUnwrap(model.results.cards.first)
    XCTAssertEqual(card.lines, ["_foo skipped: not a word Forge knows"])
    XCTAssertEqual(card.words.map(\.reason), ["not a word Forge knows"])
    XCTAssertFalse(card.hasUndo, "there is nothing to put back")
    XCTAssertEqual(try Data(contentsOf: named), before)
    XCTAssertTrue(model.history.isEmpty)
    XCTAssertNil(model.lastError)
  }

  /// A long word with one slip in it and one thing it could be: put right
  /// without asking, and said.
  func test_aSlipInALongWordIsPutRight_andSaid() async throws {
    let (named, before) = try await rename(to: "a_100px_privcy.png")
    let right = home.appendingPathComponent("a_100px_privacy.png")
    let card = try XCTUnwrap(model.results.cards.first)
    XCTAssertEqual(card.lines, ["_100px", "_privcy read as _privacy"])
    XCTAssertFalse(exists(named), "the name was put right")
    XCTAssertEqual(width(of: right), 100)
    XCTAssertTrue(card.hasUndo)
    XCTAssertTrue(model.undoLast())
    XCTAssertEqual(try Data(contentsOf: right), before, "and the original is as it was")
    XCTAssertNil(model.lastError)
  }

  /// A short word is a name as often as a slip: it is asked about, and
  /// nothing is done until it is answered.
  func test_aSlipInAShortWordIsAskedAbout() async throws {
    let (named, before) = try await rename(to: "a_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    XCTAssertEqual(card.lines, ["_gary is not a word Forge knows. Did you mean _gray?"])
    XCTAssertEqual(card.choices.map(\.title), ["Use _gray", "Leave it"])
    XCTAssertTrue(card.words.isEmpty, "a question is one sentence, and no list")
    XCTAssertEqual(try Data(contentsOf: named), before, "nothing is done meanwhile")

    model.results.choose("Use _gray", on: card.id)
    try await waitFor { self.model.results.cards.contains { $0.lines == ["_gary read as _gray"] } }
    // A tool that has been used is taken out of the name, as it always was.
    let made = try XCTUnwrap(model.results.cards.first?.file)
    XCTAssertEqual(contents(of: home), [made.lastPathComponent], "one file, under the name put right and spent")
    XCTAssertFalse(exists(named))
    XCTAssertNotEqual(try Data(contentsOf: made), before, "it was made gray")
    XCTAssertNil(model.lastError)
  }

  /// The question waits, and things change while it does. Answered after
  /// the folder was switched off, nothing in it is touched.
  func test_answeredAfterTheFolderWasSwitchedOff_nothingIsRenamed() async throws {
    let (named, before) = try await rename(to: "a_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    model.folders.forEach { model.toggleFolder($0, active: false) }
    model.results.choose("Use _gray", on: card.id)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertEqual(contents(of: home), ["a_gary.png"])
    XCTAssertEqual(try Data(contentsOf: named), before)
    XCTAssertNil(model.lastError)
  }

  /// Answered when another file has taken the name, that one is not the
  /// file that was asked about.
  func test_answeredWhenAnotherFileHasTheName_itIsLeftAlone() async throws {
    let (named, _) = try await rename(to: "a_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    let other = try Fixture.image(at: path("other.png"), width: 40, height: 30)
    try FileManager.default.removeItem(at: named)
    try FileManager.default.moveItem(at: other, to: named)
    model.results.choose("Use _gray", on: card.id)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertEqual(contents(of: home), ["a_gary.png"])
    XCTAssertEqual(width(of: named), 40)
    XCTAssertNil(model.lastError)
  }

  /// Answered when the file has gone: nothing, and no complaint.
  func test_answeredWhenTheFileHasGone_nothingIsSaid() async throws {
    let (named, _) = try await rename(to: "a_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    try FileManager.default.removeItem(at: named)
    model.results.choose("Use _gray", on: card.id)
    try await Task.sleep(nanoseconds: 1_200_000_000)
    XCTAssertEqual(contents(of: home), [])
    XCTAssertNil(model.lastError)
  }

  /// `_1x` on a picture whose DPI says nothing of a screen: it is left as
  /// it is, and the card says what to write instead.
  func test_aDensityWithNothingToRead_isLeft_andTheCardSaysWhy() async throws {
    let (named, before) = try await rename(to: "a_1x.png")
    let card = try XCTUnwrap(model.results.cards.first)
    let refusal = try XCTUnwrap({ () -> String? in
      do { _ = try Density.factor(dpi: ImageProcessor.dpi(of: named), to: 1); return nil } catch { return error.localizedDescription }
    }(), "the fixture is no Retina screenshot")
    XCTAssertEqual(card.lines, [refusal])
    XCTAssertFalse(card.hasUndo)
    XCTAssertEqual(try Data(contentsOf: named), before)
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertTrue(model.history.isEmpty)
    XCTAssertNil(model.lastError)
  }

  // MARK: - `_help`

  /// `_help` typed onto a name: the words for that kind of file are shown,
  /// the file has the name it had, and nothing is done to it.
  func test_helpTypedOntoAName_showsTheWords_andGivesTheNameBack() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    let before = try Data(contentsOf: source)
    try await Task.sleep(nanoseconds: 800_000_000)
    try FileManager.default.moveItem(at: source, to: home.appendingPathComponent("a_help.png"))
    try await waitFor { self.model.help.current != nil }
    let asked = try XCTUnwrap(model.help.current)
    XCTAssertEqual(asked.file?.lastPathComponent, "a.png")
    XCTAssertEqual(asked.kind, .image)
    XCTAssertEqual(contents(of: home), ["a.png"])
    XCTAssertEqual(try Data(contentsOf: source), before)
    try await Task.sleep(nanoseconds: 800_000_000)
    XCTAssertTrue(model.results.cards.isEmpty)
    XCTAssertTrue(model.history.isEmpty)
    XCTAssertNil(model.lastError)
  }

  /// With other words before it, it is help all the same: the name goes
  /// back to what it was.
  func test_helpAfterOtherWords_isHelp() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    try await Task.sleep(nanoseconds: 800_000_000)
    try FileManager.default.moveItem(at: source, to: home.appendingPathComponent("a_300px_HELP.png"))
    try await waitFor { self.model.help.current != nil }
    XCTAssertEqual(contents(of: home), ["a.png"])
    XCTAssertEqual(width(of: source), 400)
  }

  /// Outside a watched folder a hand rename is heard too, and asks the same.
  func test_helpTypedOutsideAWatchedFolder_isHelpToo() async throws {
    try watch()
    let elsewhere = try folder("elsewhere")
    let named = try Fixture.image(at: elsewhere.appendingPathComponent("b_help.png"), width: 40, height: 30)
    await model.renamedByHand(named, before: "b.png")
    XCTAssertEqual(model.help.current?.file?.lastPathComponent, "b.png")
    XCTAssertEqual(contents(of: elsewhere), ["b.png"])
    // Given its name back by Forge: that is no rename by hand to be heard.
    XCTAssertTrue(model.wroteThis(elsewhere.appendingPathComponent("b.png")))
    await model.renamedByHand(elsewhere.appendingPathComponent("b.png"), before: "b_help.png")
    XCTAssertEqual(contents(of: elsewhere), ["b.png"])
    XCTAssertTrue(model.results.cards.isEmpty)
  }

  /// A word from the list, done to the file that asked: what typing it
  /// would have done, with a card that puts it back.
  func test_aWordChosenFromTheList_isDoneToTheFile() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    let gray = try XCTUnwrap(Vocabulary.all().first { $0.word == "gray" })
    await model.apply(gray, to: source)
    XCTAssertEqual(model.results.cards.count, 1)
    XCTAssertEqual(model.results.cards.first?.hasUndo, true)
    XCTAssertEqual(model.history.count, 1)
    XCTAssertNil(model.lastError)
  }

  /// A click on a word: done where there is a file it can be done to, and
  /// copied where there is none, or the word is not for that file.
  func test_aClickOnAWord_isDoneOrCopied() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    var copied: [String] = []
    model.copyWord = { copied.append($0.word) }
    func entry(_ word: String) throws -> WordEntry { try XCTUnwrap(Vocabulary.all().first { $0.word == word }) }

    XCTAssertEqual(model.choose(try entry("gray"), for: []), .copied, "nothing is selected")
    XCTAssertEqual(model.choose(try entry("mute"), for: [source]), .copied, "nothing to mute in a picture")
    XCTAssertEqual(model.choose(try entry("800px"), for: [source]), .copied, "an example")
    XCTAssertEqual(copied, ["gray", "mute", "800px"])
    XCTAssertTrue(model.results.cards.isEmpty)

    // A folder, or a file of no kind Forge knows, is not something to do it to.
    let plain = path("README")
    try Data("words".utf8).write(to: plain)
    XCTAssertEqual(model.choose(try entry("privacy"), for: [home, plain]), .copied)
    XCTAssertEqual(copied.count, 4)

    // Clicked twice in a hurry, it is done once.
    XCTAssertEqual(model.choose(try entry("gray"), for: [source]), .done)
    _ = model.choose(try entry("gray"), for: [source])
    try await waitFor { !self.model.results.cards.isEmpty }
    try await Task.sleep(nanoseconds: 1_500_000_000)
    XCTAssertEqual(model.results.cards.count, 1)
    XCTAssertEqual(model.history.count, 1)
    XCTAssertEqual(copied.count, 4)
    XCTAssertNil(model.lastError)
  }

  /// A word with a number in it is an example, and an example is not done.
  func test_aWordThatIsAnExample_isNotDone() async throws {
    let source = try Fixture.image(at: try folder("watched").appendingPathComponent("a.png"), width: 400, height: 300)
    try watch()
    let width = try XCTUnwrap(Vocabulary.all().first { $0.word == "800px" })
    await model.apply(width, to: source)
    XCTAssertTrue(model.results.cards.isEmpty)
    XCTAssertEqual(self.width(of: source), 400)
  }

  /// A density is asked of pictures. A folder that says `_1x` and is given
  /// a film has nothing to refuse it for.
  func test_aDensityIsAskedOfPicturesOnly() async throws {
    var preset = RulePreset(name: "1x", description: "", category: .image, actions: [.tool(.density(1))])
    preset.inherited = NameTokens.read("shot_1x.png")
    let note = path("note.txt")
    try Data("words".utf8).write(to: note)
    let refused = await AppModel.densityRefused(note, by: preset)
    XCTAssertNil(refused)
    let film = path("clip.mov")
    try Data().write(to: film)
    let alsoRefused = await AppModel.densityRefused(film, by: preset)
    XCTAssertNil(alsoRefused)
  }

  func test_aSlipLeftAsItIs_nothingIsDone() async throws {
    let (named, before) = try await rename(to: "a_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    model.results.choose("Leave it", on: card.id)
    try await Task.sleep(nanoseconds: 1_500_000_000)
    XCTAssertTrue(model.results.cards.isEmpty, "it was said already")
    XCTAssertEqual(try Data(contentsOf: named), before)
    XCTAssertTrue(model.history.isEmpty)
  }

  /// Left as it is, with a word beside it: the word is done.
  func test_aSlipLeftAsItIs_theWordBesideItIsDone() async throws {
    let (named, _) = try await rename(to: "a_100px_gary.png")
    let card = try XCTUnwrap(model.results.cards.first)
    XCTAssertEqual(card.choices.map(\.title), ["Use _gray", "Leave it"])
    model.results.choose("Leave it", on: card.id)
    try await waitFor { self.model.results.cards.contains { $0.hasUndo } }
    XCTAssertEqual(model.results.cards.first?.lines, ["_100px", "_gary skipped: not a word Forge knows"])
    XCTAssertEqual(width(of: named), 100)
    XCTAssertNil(model.lastError)
  }
}
