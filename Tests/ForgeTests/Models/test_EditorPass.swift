import XCTest
import AppKit
@testable import Forge

/// The editor's history: every edit undoes under its name and redoes.
final class EditorDocumentTests: XCTestCase {
  private func blankState(_ steps: [Action] = []) -> EditorState {
    EditorState(category: .image, formats: [], steps: steps, questions: [], nameTemplate: "",
                showsFormats: false, showsTemplate: false, inputFormats: [], nameTrigger: "", gate: nil)
  }

  private func manager() -> UndoManager {
    let undo = UndoManager()
    undo.groupsByEvent = false
    return undo
  }

  private func edit(_ undo: UndoManager, _ body: () -> Void) {
    undo.beginUndoGrouping()
    body()
    undo.endUndoGrouping()
  }

  func test_removingAStepUndoesAndRedoesUnderItsName() {
    let step = Action(.quality(level: 80))
    let document = EditorDocument(blankState([step]))
    let undo = manager()

    edit(undo) { document.change("Remove Step", undo: undo) { _ = $0.steps.removeStep(id: step.id) } }
    XCTAssertTrue(document.state.steps.isEmpty)
    XCTAssertEqual(undo.undoActionName, "Remove Step")

    undo.undo()
    XCTAssertEqual(document.state.steps.map(\.id), [step.id])
    XCTAssertEqual(undo.redoActionName, "Remove Step")

    undo.redo()
    XCTAssertTrue(document.state.steps.isEmpty)
  }

  func test_anEditThatChangesNothingLeavesNoUndo() {
    let document = EditorDocument(blankState())
    let undo = manager()
    // Outside a group: registering anything here would throw.
    document.change("Change Kind", undo: undo) { $0.category = .image }
    XCTAssertFalse(undo.canUndo)
  }

  func test_aQuickRunOfTheSameEditIsOneUndo() {
    let document = EditorDocument(blankState())
    let undo = manager()
    edit(undo) { document.change("Change Trigger Word", undo: undo, coalescing: true) { $0.nameTrigger = "w" } }
    // Folded into the first: no group is open, so registering would throw.
    for word in ["we", "web"] {
      document.change("Change Trigger Word", undo: undo, coalescing: true) { $0.nameTrigger = word }
    }
    undo.undo()
    XCTAssertEqual(document.state.nameTrigger, "")
    XCTAssertFalse(undo.canUndo)
  }

  func test_quickEditsOnTwoStepsAreTwoUndos() {
    let first = Action(.quality(level: 80))
    let second = Action(.quality(level: 60))
    let document = EditorDocument(blankState([first, second]))
    let undo = manager()
    let set = { (index: Int, level: Int) in
      document.change("Change Step", undo: undo, coalescing: true) { $0.steps[index].operation = .quality(level: level) }
    }
    edit(undo) { set(0, 70) }
    edit(undo) { set(1, 50) }
    undo.undo()
    XCTAssertEqual(document.state.steps.map(\.operation), [.quality(level: 70), .quality(level: 60)])
    undo.undo()
    XCTAssertEqual(document.state.steps.map(\.operation), [.quality(level: 80), .quality(level: 60)])
  }

  func test_closingTheEditorLeavesNothingInTheEditMenu() {
    let document = EditorDocument(blankState())
    let undo = manager()
    edit(undo) { document.change("Change Kind", undo: undo) { $0.category = .audio } }
    document.forget(undo)
    XCTAssertFalse(undo.canUndo)
  }

  func test_changingTheKindKeepsEveryStep() {
    let crop = Action(.resize(width: 1080, height: 1080, fitMode: .cropCenter))
    let document = EditorDocument(blankState([crop]))
    let undo = manager()
    edit(undo) { document.change("Change Kind", undo: undo) { $0.category = .audio } }
    XCTAssertEqual(document.state.steps.map(\.id), [crop.id])
    edit(undo) { document.change("Change Kind", undo: undo) { $0.category = .image } }
    XCTAssertTrue(document.state.steps[0].applies(to: .image))
  }
}

/// Steps that do nothing for the kind are kept on the canvas and left out of
/// what is saved.
final class EditorApplicabilityTests: XCTestCase {
  func test_aCropDoesNotApplyToSoundButMetadataDoes() {
    let crop = Action(.resize(width: 1080, height: 1080, fitMode: .cropCenter))
    let privacy = Action(.stripMetadata(policy: .stripAll))
    XCTAssertFalse(crop.applies(to: .audio))
    XCTAssertTrue(privacy.applies(to: .audio))
    XCTAssertTrue(crop.applies(to: .custom))
  }

  func test_whatDoesNotApplyIsLeftOutAtAnyDepth() {
    let inner = Action(.resize(width: 100, height: nil, fitMode: .proportional))
    var fork = Action(.split([Branch(name: "A"), Branch(name: "B")]))
    fork.branches[0].actions = [inner, Action(.stripMetadata(policy: .stripAll))]
    let steps = [Action(.quality(level: 80)), fork]

    XCTAssertEqual(steps.countNotApplying(to: .audio), 2)
    let kept = steps.keeping(applicableTo: .audio)
    XCTAssertEqual(kept.count, 1)
    XCTAssertEqual(kept[0].branches[0].actions.count, 1)
    XCTAssertEqual(steps.keeping(applicableTo: .image).count, 2)
  }
}

/// Moving with the keyboard or the right-click menu.
final class EditorMoveTests: XCTestCase {
  func test_aStepMovesInsideItsOwnChain() {
    let a = Action(.quality(level: 80)), b = Action(.filter(type: .sepia))
    var steps = [a, b]
    XCTAssertTrue(steps.moveStep(id: b.id, by: -1))
    XCTAssertEqual(steps.map(\.id), [b.id, a.id])
    XCTAssertFalse(steps.canMoveStep(id: b.id, by: -1), "already first")
  }

  func test_aStepInAnArmMovesInsideTheArm() {
    let a = Action(.quality(level: 80)), b = Action(.filter(type: .sepia))
    var fork = Action(.split([Branch(name: "A"), Branch(name: "B")]))
    fork.branches[0].actions = [a, b]
    var steps = [fork]
    XCTAssertTrue(steps.moveStep(id: a.id, by: 1))
    XCTAssertEqual(steps[0].branches[0].actions.map(\.id), [b.id, a.id])
  }

  func test_updateFindsAStepAtAnyDepth() {
    let a = Action(.quality(level: 80))
    var fork = Action(.split([Branch(name: "A"), Branch(name: "B")]))
    fork.branches[1].actions = [a]
    var steps = [fork]
    XCTAssertTrue(steps.updateStep(id: a.id) { $0.operation = .quality(level: 50) })
    XCTAssertEqual(steps[0].branches[1].actions[0].operation, .quality(level: 50))
  }
}

/// The numbers and words typed into a block.
final class EditorTokenTests: XCTestCase {
  func test_aRangeBelowZeroTakesAMinus() {
    XCTAssertEqual(NumberToken.digits(of: "-250", range: -10_000...10_000), "-250")
    XCTAssertEqual(NumberToken.digits(of: "-", range: -10_000...10_000), "-")
    XCTAssertEqual(NumberToken.digits(of: "-250", range: 1...100), "250", "no minus where the range cannot go below zero")
  }

  func test_theDigitCapComesFromTheRange() {
    XCTAssertEqual(NumberToken.digits(of: "200000", range: 50...200_000), "200000")
    XCTAssertEqual(NumberToken.digits(of: "1234", range: 1...100), "123")
  }

  func test_aDecimalReadsACommaAsAPoint() {
    XCTAssertEqual(DecimalText.parse("1,5"), 1.5)
    XCTAssertEqual(DecimalText.parse("1."), 1)
    XCTAssertNil(DecimalText.parse(""))
    XCTAssertEqual(DecimalText.show(1.5), "1.5")
  }

  func test_divideReadsAsASentence() {
    XCTAssertEqual(Tool.Division.Way.pages.word, "Every")
    XCTAssertEqual(Tool.Division.Way.pages.unit, "pages")
    XCTAssertEqual(Tool.Division.Way.parts.unit, "parts")
    let titles = Tool.Division.Way.allCases.map(\.title)
    XCTAssertEqual(Set(titles).count, titles.count, "the menu tells every way apart")
  }

  func test_aRecognitionLanguageIsNamedInWords() {
    XCTAssertEqual(ActionRow.languageName(""), "Detect automatically")
    XCTAssertNotEqual(ActionRow.languageName("en-US"), "en-US")
  }
}

/// The library: one picture per block, colours that mean one thing.
final class EditorLibraryTests: XCTestCase {
  func test_everyBlockHasItsOwnPictureAndItExists() {
    let entries = LibraryEntry.all(for: .custom)
    let symbols = entries.map(\.symbol)
    let repeated = Dictionary(grouping: entries, by: \.symbol).filter { $0.value.count > 1 }.mapValues { $0.map(\.title) }
    XCTAssertEqual(Set(symbols).count, symbols.count, "blocks share a picture: \(repeated)")
    for entry in entries {
      XCTAssertNotNil(NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil), "\(entry.title): \(entry.symbol)")
    }
    for group in LibraryEntry.Group.allCases {
      XCTAssertNotNil(NSImage(systemSymbolName: group.symbol, accessibilityDescription: nil), "\(group.rawValue): \(group.symbol)")
    }
  }

  func test_aKindsGroupWearsThatKindsColourAndTheRestAreGray() {
    XCTAssertEqual(LibraryEntry.Group.sound.color, PresetCategory.audio.tint)
    XCTAssertEqual(LibraryEntry.Group.film.color, PresetCategory.video.tint)
    for group in [LibraryEntry.Group.output, .ask, .transform, .encode, .privacy, .logic] {
      XCTAssertEqual(group.color, .gray, group.rawValue)
    }
  }

  func test_aStepLooksTheSameOnTheCanvasAsInTheLibrary() {
    for kind in ActionKind.allCases {
      XCTAssertEqual(Action(kind.blank(for: .image)).symbol, kind.symbol, kind.title)
    }
  }
}

/// Save keeps what the preset went in with: steps are only judged against the
/// kind once the kind has changed.
final class EditorKeepsStepsTests: XCTestCase {
  private func state(_ category: PresetCategory, _ steps: [Action]) -> EditorState {
    EditorState(category: category, formats: [], steps: steps, questions: [], nameTemplate: "",
                showsFormats: false, showsTemplate: false, inputFormats: [], nameTrigger: "", gate: nil)
  }

  func test_aVideoPresetKeepsItsSizeLimitWhenTheKindIsUnchanged() {
    let limit = Action(.limitSize(bytes: 16_000_000))
    let document = EditorDocument(state(.video, [limit]))

    XCTAssertFalse(document.hasChangedKind)
    XCTAssertTrue(document.keeps(limit))
  }

  func test_anAudioPresetKeepsItsQualityWhenTheKindIsUnchanged() {
    let quality = Action(.quality(level: 60))
    let document = EditorDocument(state(.audio, [quality]))

    XCTAssertTrue(document.keeps(quality))
  }

  func test_aStepThatDoesNothingForTheNewKindIsLeftOutOnlyAfterTheKindChanges() {
    let crop = Action(.resize(width: 1080, height: 1080, fitMode: .cropCenter))
    let document = EditorDocument(state(.image, [crop]))
    XCTAssertTrue(document.keeps(crop))

    document.change("Change Kind", undo: nil) { $0.category = .audio }
    XCTAssertTrue(document.hasChangedKind)
    XCTAssertFalse(document.keeps(crop))

    document.change("Change Kind", undo: nil) { $0.category = .image }
    XCTAssertTrue(document.keeps(crop))
  }
}
