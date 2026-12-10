import XCTest
import UniformTypeIdentifiers
@testable import Forge

/// A photo, a sound and a letter together: each becomes what its kind most
/// often becomes, in one go, instead of three turns of "one kind at a time".
final class SbavatureMixedTests: BaseTestCase {

  private func rtf(_ name: String) throws -> ProcessableFile {
    try Data(#"{\rtf1\ansi Hello}"#.utf8).write(to: path(name))
    return try ProcessableFile(url: path(name))
  }

  func test_eachKindHasAUsualFormat() throws {
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.png")))
    let sound = try ProcessableFile(url: try Fixture.audio(at: path("sound.wav")))
    let letter = try rtf("letter.rtf")

    XCTAssertEqual(ConvertKind.usual(for: photo), .jpeg)
    XCTAssertEqual(ConvertKind.usual(for: sound)?.preferredFilenameExtension, "m4a")
    XCTAssertEqual(ConvertKind.usual(for: letter), .pdf)
  }

  /// A file already in that format has nothing to become: it stays as it is.
  func test_aFileAlreadyInItsUsualFormatStays() throws {
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.jpg")))
    let scan = try ProcessableFile(url: try Fixture.pdf(at: path("scan.pdf"), pages: 1))
    XCTAssertNil(ConvertKind.usual(for: photo))
    XCTAssertNil(ConvertKind.usual(for: scan))
  }

  func test_theUsualPresetConvertsToThatFormat() throws {
    let sound = try ProcessableFile(url: try Fixture.audio(at: path("sound.wav")))
    let preset = try XCTUnwrap(ConvertKind.usualPreset(for: sound))
    XCTAssertEqual(preset.actions, [.convertFormat(to: try XCTUnwrap(ConvertKind.usual(for: sound)))])
    XCTAssertEqual(ConvertKind.usual(for: sound)?.preferredFilenameExtension, "m4a")
  }

  /// Chosen, it is a choice Convert can run; any other choice lets it go.
  func test_eachItsUsualWayIsAChoiceOfItsOwn() {
    let usual = ConvertChoice().eachUsual()
    XCTAssertTrue(usual.isUsual)
    XCTAssertTrue(usual.isRunnable(against: []))
    XCTAssertFalse(usual.choosing(.png).isUsual)
    XCTAssertFalse(usual.cleared().isUsual)
    XCTAssertFalse(ConvertChoice().isRunnable(against: []))
  }

  /// What the row says, so nobody has to guess what "usual" means.
  func test_theRowSaysWhatEachKindBecomes() throws {
    let files = [
      try ProcessableFile(url: try Fixture.image(at: path("a.png"))),
      try ProcessableFile(url: try Fixture.image(at: path("b.png"))),
      try ProcessableFile(url: try Fixture.image(at: path("c.jpg"))),
      try ProcessableFile(url: try Fixture.audio(at: path("sound.wav"))),
    ]
    XCTAssertEqual(ConvertKind.usualSummary(of: files), "2 images → JPEG · 1 audio file → M4A · 1 stays as it is")
    XCTAssertNil(ConvertKind.usualSummary(of: [files[2]]), "nothing to become, nothing offered")
  }

  /// One run, each file its own way: a PNG and a WAV come out JPEG and M4A.
  func test_aMixedBatchComesOutEachItsUsualWay() async throws {
    let files = [
      try ProcessableFile(url: try Fixture.image(at: path("photo.png"))),
      try ProcessableFile(url: try Fixture.audio(at: path("sound.wav"))),
    ]
    let out = try folder("out")
    let jobs = files.compactMap { file in ConvertKind.usualPreset(for: file).map { Batch.Job(file: file, preset: $0, destination: out) } }
    let report = await Batch.run(jobs, mode: .copyTo, limit: 2, coordinator: coordinator()) { _ in }

    XCTAssertEqual(report.converted, 2)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), ["photo.jpg", "sound.m4a"])
  }

  /// The menu beside the pointer: the same row, one press, each file its way.
  @MainActor
  func test_theDragMenuOffersEachItsUsualWay() async throws {
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.png")))
    let sound = try ProcessableFile(url: try Fixture.audio(at: path("sound.wav")))
    let kept = try ProcessableFile(url: try Fixture.image(at: path("kept.jpg")))
    var ran: [String: [Forge.Operation]] = [:]
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: photo, convert: { file, preset in
      ran[file.fileName] = preset.actions
      return []
    })
    session.files = [photo, sound, kept]

    XCTAssertTrue(session.questions.isEmpty, "nothing else suits them all")
    XCTAssertEqual(session.usualSummary, "1 image → JPEG · 1 audio file → M4A · 1 stays as it is")
    session.chooseEachUsual()
    await session.run()

    XCTAssertEqual(ran["photo.png"], [.convertFormat(to: .jpeg)])
    XCTAssertEqual(ran["sound.wav"], [.convertFormat(to: try XCTUnwrap(ConvertKind.usual(for: sound)))])
    XCTAssertNil(ran["kept.jpg"], "already JPEG, it stays as it is")
    guard case .done = session.state else { return XCTFail("\(session.state)") }
  }

  /// Held over the menu, files of several kinds are let go on that row, as
  /// one file is on a format: it was a button that only a click could press.
  @MainActor
  func test_filesOfSeveralKindsAreLetGoOnEachItsUsualWay() async throws {
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.png")))
    let sound = try ProcessableFile(url: try Fixture.audio(at: path("sound.wav")))
    var ran: [String] = []
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: photo, convert: { file, _ in
      ran.append(file.fileName)
      return []
    })
    session.files = [photo, sound]
    let tiles = DropTiles(), panel = AskPanel(session: session, tiles: tiles) {}
    defer { panel.close() }
    tiles.isLive = true
    panel.appear(takingKeys: false)
    try await Task.sleep(nanoseconds: 800_000_000)

    let place = try XCTUnwrap(tiles.frames[AskSession.eachUsual], "the row is somewhere files can be let go")
    XCTAssertEqual(tiles.tile(at: CGPoint(x: place.midX, y: place.midY)), AskSession.eachUsual)

    session.choose(AskSession.eachUsual.answer, for: AskSession.eachUsual.question)
    await session.run()
    XCTAssertEqual(ran.sorted(), ["photo.png", "sound.wav"])
    XCTAssertNil(session.answers[.format], "it is not a format, and is not kept as one")
  }

  /// The menu is drawn again whenever what is held passes to another choice.
  /// Its choices are worked out once, and again when what they come from changes.
  @MainActor
  func test_theMenusChoicesAreRemembered_untilTheFilesOrTheControlsChange() throws {
    defer { DoThisTo.chosen = [:] }
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.png")))
    let sound = try ProcessableFile(url: try Fixture.audio(at: path("sound.wav")))
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: photo, convert: { _, _ in [] })

    let tools = session.choices(for: .tool).map(\.label), formats = session.choices(for: .format).map(\.label)
    XCTAssertGreaterThan(tools.count, 1)
    XCTAssertEqual(session.choices(for: .tool).map(\.label), tools)

    DoThisTo.chosen = [ConvertKind.image.rawValue: ["gray"]]
    XCTAssertEqual(session.choices(for: .tool).count, 1, "the controls were changed, in the menu itself")

    session.files = [sound]
    XCTAssertNotEqual(session.choices(for: .format).map(\.label), formats, "another file in the hand")
  }

  @MainActor
  func test_filesOfOneKindAreAskedAsBefore() throws {
    let photo = try ProcessableFile(url: try Fixture.image(at: path("photo.png")))
    let session = AskSession(request: AskRequest(word: .everything, over: nil), file: photo, convert: { _, _ in [] })
    XCTAssertNil(session.usualSummary)
  }
}
